#include "DBusEngine.hpp"

#include <QDBusConnection>
#include <QDBusError>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVariant>
#include <QProcess>
#include <QSet>
#include <QUuid>
#include <QVariantList>
#include <QVariantMap>

#include <algorithm>
#include <fcntl.h>
#include <linux/rfkill.h>
#include <unistd.h>

using NmSettingsMap = QMap<QString, QVariantMap>;
using ManagedObjectMap = QMap<QDBusObjectPath, QMap<QString, QVariantMap>>;

Q_DECLARE_METATYPE(NmSettingsMap)
Q_DECLARE_METATYPE(ManagedObjectMap)

namespace {

const auto kAgentPath = QStringLiteral("/org/bluez/hyprvibe/agent");
const auto kDbusPropsIface = QStringLiteral("org.freedesktop.DBus.Properties");
const auto kObjectManagerIface = QStringLiteral("org.freedesktop.DBus.ObjectManager");
const auto kPowerProfilesSvc = QStringLiteral("net.hadess.PowerProfiles");
const auto kPowerProfilesPath = QStringLiteral("/net/hadess/PowerProfiles");
const auto kBluezSvc = QStringLiteral("org.bluez");
const auto kNmSvc = QStringLiteral("org.freedesktop.NetworkManager");
const auto kNmPath = QStringLiteral("/org/freedesktop/NetworkManager");
const auto kNmActiveIface = QStringLiteral("org.freedesktop.NetworkManager.Connection.Active");
const auto kNmConnIface = QStringLiteral("org.freedesktop.NetworkManager.Settings.Connection");
const auto kNmWirelessIface = QStringLiteral("org.freedesktop.NetworkManager.Device.Wireless");

bool registerNmMetatypes() {
  static const bool registered = []() {
    qDBusRegisterMetaType<NmSettingsMap>();
    qDBusRegisterMetaType<ManagedObjectMap>();
    return true;
  }();
  return registered;
}

bool setRfkillBluetooth(bool blocked) {
  const int fd = ::open("/dev/rfkill", O_RDWR | O_CLOEXEC);
  if (fd < 0) return false;
  struct rfkill_event ev {};
  ev.op = RFKILL_OP_CHANGE_ALL;
  ev.type = RFKILL_TYPE_BLUETOOTH;
  ev.soft = blocked ? 1 : 0;
  const ssize_t n = ::write(fd, &ev, sizeof(ev));
  ::close(fd);
  return n == static_cast<ssize_t>(sizeof(ev));
}

bool touchesAnyProp(const QVariantMap& changed,
                    const QStringList& invalidated,
                    std::initializer_list<QLatin1String> keys) {
  for (const QLatin1String key : keys) {
    if (changed.contains(key) || invalidated.contains(key)) return true;
  }
  return false;
}

QStringList objectPathStrings(const QList<QDBusObjectPath>& objs) {
  QStringList out;
  out.reserve(objs.size());
  for (const QDBusObjectPath& obj : objs) out.append(obj.path());
  return out;
}

void dbusSendAsync(const QString& service,
                   const QString& path,
                   const QString& iface,
                   const QString& method,
                   const QVariantList& args = {}) {
  QDBusMessage msg = QDBusMessage::createMethodCall(service, path, iface, method);
  if (!args.isEmpty()) msg.setArguments(args);
  QDBusConnection::systemBus().asyncCall(msg);
}

template <typename... ReplyTs, typename Callback>
void dbusCallAsync(QObject* ctx,
                   const QString& service,
                   const QString& path,
                   const QString& iface,
                   const QString& method,
                   const QVariantList& args,
                   int timeoutMs,
                   Callback&& cb) {
  QDBusMessage msg = QDBusMessage::createMethodCall(service, path, iface, method);
  if (!args.isEmpty()) msg.setArguments(args);
  auto* watcher = new QDBusPendingCallWatcher(
      QDBusConnection::systemBus().asyncCall(msg, timeoutMs), ctx);
  QObject::connect(watcher, &QDBusPendingCallWatcher::finished, ctx,
                   [cb = std::forward<Callback>(cb)](QDBusPendingCallWatcher* call) mutable {
                     call->deleteLater();
                     QDBusPendingReply<ReplyTs...> reply = *call;
                     cb(reply);
                   });
}

template <typename Callback>
void dbusGetPropAsync(QObject* ctx,
                      const QString& service,
                      const QString& path,
                      const QString& iface,
                      const QString& prop,
                      Callback&& cb,
                      int timeoutMs = -1) {
  dbusCallAsync<QDBusVariant>(
      ctx, service, path, kDbusPropsIface, QStringLiteral("Get"), {iface, prop}, timeoutMs,
      [cb = std::forward<Callback>(cb)](const QDBusPendingReply<QDBusVariant>& reply) mutable {
        if (reply.isError()) cb(QVariant(), false);
        else cb(reply.value().variant(), true);
      });
}

template <typename Callback>
void dbusGetAllPropsAsync(QObject* ctx,
                          const QString& service,
                          const QString& path,
                          const QString& iface,
                          Callback&& cb,
                          int timeoutMs = -1) {
  dbusCallAsync<QVariantMap>(
      ctx, service, path, kDbusPropsIface, QStringLiteral("GetAll"), {iface}, timeoutMs,
      [cb = std::forward<Callback>(cb)](const QDBusPendingReply<QVariantMap>& reply) mutable {
        if (reply.isError()) cb(QVariantMap(), false);
        else cb(reply.value(), true);
      });
}

void dbusSetPropAsync(const QString& service,
                      const QString& path,
                      const QString& iface,
                      const QString& prop,
                      const QVariant& value) {
  dbusSendAsync(service, path, kDbusPropsIface, QStringLiteral("Set"),
                {iface, prop, QVariant::fromValue(QDBusVariant(value))});
}

template <typename Callback>
void dbusSetPropAsync(QObject* ctx,
                      const QString& service,
                      const QString& path,
                      const QString& iface,
                      const QString& prop,
                      const QVariant& value,
                      Callback&& cb,
                      int timeoutMs = -1) {
  dbusCallAsync<>(ctx, service, path, kDbusPropsIface, QStringLiteral("Set"),
                  {iface, prop, QVariant::fromValue(QDBusVariant(value))},
                  timeoutMs, std::forward<Callback>(cb));
}

void findWifiDeviceAsync(
    QObject* ctx,
    bool requireConnected,
    std::function<void(const QString& devPath, const QString& activeConnPath, bool callError, const QString& err)> cb) {
  dbusCallAsync<QList<QDBusObjectPath>>(
      ctx, kNmSvc, kNmPath, kNmSvc, QStringLiteral("GetAllDevices"), {}, -1,
      [ctx, requireConnected, cb = std::move(cb)](const QDBusPendingReply<QList<QDBusObjectPath>>& reply) mutable {
        if (reply.isError()) {
          cb(QString(), QString(), true, reply.error().message());
          return;
        }
        const QStringList paths = objectPathStrings(reply.value());
        hyprvibe::dbusGather<QVariantMap>(
            paths,
            [ctx](const QString& path, auto&& done) {
              dbusGetAllPropsAsync(ctx, kNmSvc, path,
                                   QStringLiteral("org.freedesktop.NetworkManager.Device"),
                                   std::forward<decltype(done)>(done));
            },
            [requireConnected, cb = std::move(cb)](const QStringList& ordered,
                                                   const QMap<QString, QVariantMap>& propsByPath) {
              for (const QString& p : ordered) {
                const auto it = propsByPath.constFind(p);
                if (it == propsByPath.constEnd()) continue;
                const uint dtype = it.value().value(QStringLiteral("DeviceType")).toUInt();
                const uint dstate = it.value().value(QStringLiteral("State")).toUInt();
                if (dtype == 2 && (!requireConnected || dstate == 100)) {
                  const QString ac = it.value().value(QStringLiteral("ActiveConnection"))
                                         .value<QDBusObjectPath>().path();
                  cb(p, ac, false, QString());
                  return;
                }
              }
              cb(QString(), QString(), false, QStringLiteral("No Wi-Fi adapter"));
            });
      });
}

void findSavedWifiConnectionAsync(
    QObject* ctx,
    const QByteArray& ssidBytes,
    std::function<void(const QString& connPath, const NmSettingsMap& settings)> cb) {
  dbusCallAsync<QList<QDBusObjectPath>>(
      ctx, kNmSvc, QStringLiteral("/org/freedesktop/NetworkManager/Settings"),
      QStringLiteral("org.freedesktop.NetworkManager.Settings"),
      QStringLiteral("ListConnections"), {}, -1,
      [ctx, ssidBytes, cb = std::move(cb)](const QDBusPendingReply<QList<QDBusObjectPath>>& reply) mutable {
        if (reply.isError() || reply.value().isEmpty()) {
          cb(QString(), NmSettingsMap());
          return;
        }
        const QStringList paths = objectPathStrings(reply.value());
        hyprvibe::dbusGather<NmSettingsMap>(
            paths,
            [ctx](const QString& path, auto&& done) {
              dbusCallAsync<NmSettingsMap>(
                  ctx, kNmSvc, path, kNmConnIface, QStringLiteral("GetSettings"), {}, -1,
                  [done = std::forward<decltype(done)>(done)](const QDBusPendingReply<NmSettingsMap>& sr) mutable {
                    if (sr.isError()) done(NmSettingsMap(), false);
                    else done(sr.value(), true);
                  });
            },
            [ssidBytes, cb = std::move(cb)](const QStringList& ordered,
                                            const QMap<QString, NmSettingsMap>& settingsByPath) {
              for (const QString& p : ordered) {
                const auto it = settingsByPath.constFind(p);
                if (it == settingsByPath.constEnd()) continue;
                const NmSettingsMap& map = it.value();
                if (map.value(QStringLiteral("connection")).value(QStringLiteral("type")).toString() !=
                    QLatin1String("802-11-wireless")) {
                  continue;
                }
                if (map.value(QStringLiteral("802-11-wireless")).value(QStringLiteral("ssid")).toByteArray() ==
                    ssidBytes) {
                  cb(p, map);
                  return;
                }
              }
              cb(QString(), NmSettingsMap());
            });
      });
}

NmSettingsMap prepareWifiBaseProfile(const NmSettingsMap& base,
                                     const QString& ssid,
                                     bool setAutoconnect,
                                     bool isNew) {
  if (!isNew) {
    NmSettingsMap settings = base;
    QVariantMap conn = settings.value(QStringLiteral("connection"));
    conn.remove(QStringLiteral("interface-name"));
    settings.insert(QStringLiteral("connection"), conn);
    return settings;
  }
  NmSettingsMap settings;
  QVariantMap conn;
  conn.insert(QStringLiteral("id"), ssid);
  conn.insert(QStringLiteral("uuid"), QUuid::createUuid().toString(QUuid::WithoutBraces));
  conn.insert(QStringLiteral("type"), QStringLiteral("802-11-wireless"));
  if (setAutoconnect) conn.insert(QStringLiteral("autoconnect"), true);
  settings.insert(QStringLiteral("connection"), conn);

  QVariantMap wireless;
  wireless.insert(QStringLiteral("ssid"), ssid.toUtf8());
  wireless.insert(QStringLiteral("mode"), QStringLiteral("infrastructure"));
  settings.insert(QStringLiteral("802-11-wireless"), wireless);
  return settings;
}

}  // namespace

BluezAgentObject::BluezAgentObject(DBusEngine* owner) : QObject(owner), m_owner(owner) {}

bool BluezAgentObject::validatePairingDevice(const QDBusObjectPath& device, const QString& rejectMsg) {
  if (!calledFromDBus()) return false;
  if (!m_owner || m_owner->m_pairingDevPath.isEmpty() || device.path() != m_owner->m_pairingDevPath) {
    sendErrorReply(QStringLiteral("org.bluez.Error.Rejected"), rejectMsg);
    return false;
  }
  return true;
}

bool BluezAgentObject::beginDelayedPrompt(const QDBusObjectPath& device,
                                          const QString& promptType,
                                          const QString& passkey) {
  if (!validatePairingDevice(device)) return false;
  if (m_owner->m_hasPendingAgentMsg) m_owner->completePendingAgentPrompt(false, QString());
  setDelayedReply(true);
  m_owner->m_hasPendingAgentMsg = true;
  m_owner->m_pendingPromptType = promptType;
  m_owner->m_pendingAgentMsg = message();
  m_owner->deliverAgentPrompt(promptType, passkey);
  return true;
}

void BluezAgentObject::Release() {
  if (m_owner) m_owner->completePendingAgentPrompt(false, QString());
}

QString BluezAgentObject::RequestPinCode(const QDBusObjectPath& device) {
  beginDelayedPrompt(device, QStringLiteral("pin"));
  return {};
}

uint BluezAgentObject::RequestPasskey(const QDBusObjectPath& device) {
  beginDelayedPrompt(device, QStringLiteral("passkey"));
  return 0;
}

void BluezAgentObject::DisplayPinCode(const QDBusObjectPath& device, const QString& pincode) {
  if (!validatePairingDevice(device)) return;
  m_owner->deliverAgentPrompt(QStringLiteral("display_pin"), pincode);
}

void BluezAgentObject::DisplayPasskey(const QDBusObjectPath& device, uint passkey, quint16) {
  if (!validatePairingDevice(device)) return;
  m_owner->deliverAgentPrompt(QStringLiteral("display"),
                             QStringLiteral("%1").arg(passkey, 6, 10, QLatin1Char('0')));
}

void BluezAgentObject::RequestConfirmation(const QDBusObjectPath& device, uint passkey) {
  beginDelayedPrompt(device, QStringLiteral("confirmation"),
                     QStringLiteral("%1").arg(passkey, 6, 10, QLatin1Char('0')));
}

void BluezAgentObject::RequestAuthorization(const QDBusObjectPath& device) {
  beginDelayedPrompt(device, QStringLiteral("authorize"));
}

void BluezAgentObject::AuthorizeService(const QDBusObjectPath& device, const QString&) {
  (void)validatePairingDevice(device, QStringLiteral("Unsolicited service authorization rejected"));
}

void BluezAgentObject::Cancel() {
  if (m_owner) {
    m_owner->completePendingAgentPrompt(false, QString());
    m_owner->deliverAgentPrompt(QStringLiteral("canceled"), QString());
  }
}

DBusEngine::DBusEngine(QObject* parent) : QObject(parent) {
  registerNmMetatypes();
  m_pairTimer.setInterval(35000);
  m_pairTimer.setSingleShot(true);
  connect(&m_pairTimer, &QTimer::timeout, this, &DBusEngine::onPairTimeout);

  m_nmDebounce.setInterval(120);
  m_nmDebounce.setSingleShot(true);
  connect(&m_nmDebounce, &QTimer::timeout, this, &DBusEngine::onNmDebounceTimeout);

  m_pskTimer.setInterval(25000);
  m_pskTimer.setSingleShot(true);
  connect(&m_pskTimer, &QTimer::timeout, this, [this]() {
    if (!m_pskSsid.isEmpty()) finishPskConnect(false, QStringLiteral("Connection timed out"));
  });
}

DBusEngine::~DBusEngine() {
  updateNmWatches(QString(), QString());
  clearPskWatch();
  if (m_hasPendingAgentMsg) completePendingAgentPrompt(false, QString());
  unregisterAgent();
}

QString DBusEngine::bandForFrequency(uint mhz) {
  if (mhz >= 2400 && mhz < 2500) return QStringLiteral("2.4");
  if (mhz >= 4900 && mhz < 5925) return QStringLiteral("5");
  if (mhz >= 5925 && mhz < 7125) return QStringLiteral("6");
  return {};
}

QString DBusEngine::nmBandFromUi(const QString& uiBand) {
  if (uiBand == QStringLiteral("2.4")) return QStringLiteral("bg");
  if (uiBand == QStringLiteral("5")) return QStringLiteral("a");
  if (uiBand == QStringLiteral("6")) return QStringLiteral("6GHz");
  return {};
}

QString DBusEngine::uiBandFromNm(const QString& nmBand) {
  if (nmBand == QStringLiteral("bg")) return QStringLiteral("2.4");
  if (nmBand == QStringLiteral("a")) return QStringLiteral("5");
  if (nmBand == QStringLiteral("6GHz")) return QStringLiteral("6");
  return QStringLiteral("auto");
}

bool DBusEngine::isValidWifiPsk(const QString& psk) {
  const QByteArray utf8 = psk.toUtf8();
  const qsizetype len = utf8.size();
  if (len >= 8 && len <= 63) return true;
  if (len == 64) {
    for (const char ch : utf8) {
      const bool hex = (ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F');
      if (!hex) return false;
    }
    return true;
  }
  return false;
}

QString DBusEngine::nmActiveFailReason(uint reason) {
  switch (reason) {
    case 7:   // NM_ACTIVE_CONNECTION_STATE_REASON_NO_SECRETS
    case 10:  // NM_ACTIVE_CONNECTION_STATE_REASON_LOGIN_FAILED
      return QStringLiteral("Wrong password");
    case 6:   // NM_ACTIVE_CONNECTION_STATE_REASON_CONNECT_TIMEOUT
      return QStringLiteral("Connection timed out");
    case 11:  // NM_ACTIVE_CONNECTION_STATE_REASON_CONNECTION_REMOVED
      return QStringLiteral("Connection canceled");
    default:
      return QStringLiteral("Failed to connect");
  }
}

NmSettingsMap DBusEngine::buildWifiPskProfile(const NmSettingsMap& base,
                                              const QString& ssid,
                                              const QString& password,
                                              const QString& keyMgmt,
                                              bool isNew) {
  NmSettingsMap settings = prepareWifiBaseProfile(base, ssid, /*setAutoconnect=*/true, isNew);
  const QString km = (keyMgmt == QLatin1String("sae")) ? QStringLiteral("sae") : QStringLiteral("wpa-psk");
  QVariantMap wsec = settings.value(QStringLiteral("802-11-wireless-security"));
  wsec.insert(QStringLiteral("key-mgmt"), km);
  wsec.insert(QStringLiteral("psk"), password);
  wsec.remove(QStringLiteral("psk-flags"));
  settings.insert(QStringLiteral("802-11-wireless-security"), wsec);
  return settings;
}

NmSettingsMap DBusEngine::buildWifiEnterpriseProfile(const NmSettingsMap& base,
                                                     const QString& ssid,
                                                     const QString& identity,
                                                     const QString& password,
                                                     bool isNew) {
  NmSettingsMap settings = prepareWifiBaseProfile(base, ssid, /*setAutoconnect=*/false, isNew);
  QVariantMap wsec = settings.value(QStringLiteral("802-11-wireless-security"));
  wsec.insert(QStringLiteral("key-mgmt"), QStringLiteral("wpa-eap"));
  wsec.remove(QStringLiteral("psk"));
  wsec.remove(QStringLiteral("psk-flags"));
  settings.insert(QStringLiteral("802-11-wireless-security"), wsec);

  QVariantMap eap = settings.value(QStringLiteral("802-1x"));
  eap.insert(QStringLiteral("eap"), QStringList{QStringLiteral("peap")});
  eap.insert(QStringLiteral("phase2-auth"), QStringLiteral("mschapv2"));
  eap.insert(QStringLiteral("system-ca-certs"), true);
  eap.insert(QStringLiteral("identity"), identity);
  eap.insert(QStringLiteral("password"), password);
  eap.insert(QStringLiteral("auth-timeout"), 8);
  eap.remove(QStringLiteral("password-flags"));
  settings.insert(QStringLiteral("802-1x"), eap);
  return settings;
}

void DBusEngine::start() {
  if (m_started) return;
  if (qEnvironmentVariableIsSet("HYPRVIBE_NO_DAEMONS") ||
      qEnvironmentVariable("QT_QPA_PLATFORM") == QStringLiteral("offscreen")) {
    return;
  }
  QDBusConnection bus = QDBusConnection::systemBus();
  if (!bus.isConnected()) return;
  m_started = true;

  bus.connect(kPowerProfilesSvc, kPowerProfilesPath, kDbusPropsIface,
              QStringLiteral("PropertiesChanged"),
              this, SLOT(onPowerProfilePropertiesChanged(QString, QVariantMap, QStringList)));

  bus.connect(kNmSvc, kNmPath, kNmSvc, QStringLiteral("StateChanged"),
              this, SLOT(onNmChanged()));
  bus.connect(kNmSvc, kNmPath, kDbusPropsIface, QStringLiteral("PropertiesChanged"),
              this, SLOT(onNmManagerPropertiesChanged(QString, QVariantMap, QStringList)));

  refreshPowerProfile();
  refreshWifiBand();
}

void DBusEngine::updateNmWatches(const QString& wifiDevPath, const QString& activeConnPath) {
  const QString normWifi = (wifiDevPath == QLatin1String("/")) ? QString() : wifiDevPath;
  const QString normConn = (activeConnPath == QLatin1String("/")) ? QString() : activeConnPath;
  QDBusConnection bus = QDBusConnection::systemBus();

  if (normWifi != m_watchedWifiDevPath) {
    if (!m_watchedWifiDevPath.isEmpty() && bus.isConnected()) {
      bus.disconnect(kNmSvc, m_watchedWifiDevPath, kDbusPropsIface,
                     QStringLiteral("PropertiesChanged"),
                     this, SLOT(onNmWifiDevPropertiesChanged(QString, QVariantMap, QStringList)));
    }
    m_watchedWifiDevPath = normWifi;
    if (!m_watchedWifiDevPath.isEmpty() && bus.isConnected()) {
      bus.connect(kNmSvc, m_watchedWifiDevPath, kDbusPropsIface,
                  QStringLiteral("PropertiesChanged"),
                  this, SLOT(onNmWifiDevPropertiesChanged(QString, QVariantMap, QStringList)));
    }
  }

  if (normConn != m_watchedActiveConnPath) {
    if (!m_watchedActiveConnPath.isEmpty() && bus.isConnected()) {
      bus.disconnect(kNmSvc, m_watchedActiveConnPath, kDbusPropsIface,
                     QStringLiteral("PropertiesChanged"),
                     this, SLOT(onNmActiveConnPropertiesChanged(QString, QVariantMap, QStringList)));
    }
    m_watchedActiveConnPath = normConn;
    if (!m_watchedActiveConnPath.isEmpty() && bus.isConnected()) {
      bus.connect(kNmSvc, m_watchedActiveConnPath, kDbusPropsIface,
                  QStringLiteral("PropertiesChanged"),
                  this, SLOT(onNmActiveConnPropertiesChanged(QString, QVariantMap, QStringList)));
    }
  }
}

void DBusEngine::onNmChanged() {
  if (!m_nmDebounce.isActive()) m_nmDebounce.start();
}

void DBusEngine::onNmManagerPropertiesChanged(const QString& iface,
                                              const QVariantMap& changed,
                                              const QStringList& invalidated) {
  if (iface != QLatin1String("org.freedesktop.NetworkManager")) return;
  if (touchesAnyProp(changed, invalidated,
                     {QLatin1String("PrimaryConnection"),
                      QLatin1String("ActiveConnections"),
                      QLatin1String("Devices"),
                      QLatin1String("State"),
                      QLatin1String("WirelessEnabled")})) {
    onNmChanged();
  }
}

void DBusEngine::onNmWifiDevPropertiesChanged(const QString& iface,
                                              const QVariantMap& changed,
                                              const QStringList& invalidated) {
  if (iface == QLatin1String("org.freedesktop.NetworkManager.Device.Wireless")) {
    if (touchesAnyProp(changed, invalidated, {QLatin1String("ActiveAccessPoint")})) {
      onNmChanged();
    }
  } else if (iface == QLatin1String("org.freedesktop.NetworkManager.Device")) {
    if (touchesAnyProp(changed, invalidated,
                       {QLatin1String("State"), QLatin1String("ActiveConnection")})) {
      onNmChanged();
    }
  }
}

void DBusEngine::onNmActiveConnPropertiesChanged(const QString& iface,
                                                 const QVariantMap& changed,
                                                 const QStringList& invalidated) {
  if (iface != QLatin1String("org.freedesktop.NetworkManager.Connection.Active")) return;
  if (touchesAnyProp(changed, invalidated,
                     {QLatin1String("State"),
                      QLatin1String("Connection"),
                      QLatin1String("SpecificObject")})) {
    onNmChanged();
  }
}

void DBusEngine::onNmDebounceTimeout() {
  refreshWifiBand(false);
}

void DBusEngine::refreshPowerProfile() {
  if (!m_started) start();
  if (!QDBusConnection::systemBus().isConnected()) return;

  dbusGetPropAsync(
      this, kPowerProfilesSvc, kPowerProfilesPath, kPowerProfilesSvc, QStringLiteral("ActiveProfile"),
      [this](const QVariant& val, bool ok) {
        if (!ok) {
          m_powerProfileAvailable = false;
          emit powerProfileUpdated(m_powerProfile, false);
          return;
        }
        const QString prof = val.toString().trimmed();
        m_powerProfileAvailable = !prof.isEmpty();
        if (!prof.isEmpty()) m_powerProfile = prof;
        emit powerProfileUpdated(m_powerProfile, m_powerProfileAvailable);
      });
}

void DBusEngine::onPowerProfilePropertiesChanged(const QString& iface, const QVariantMap& changed, const QStringList&) {
  if (iface != kPowerProfilesSvc) return;
  if (changed.contains(QStringLiteral("ActiveProfile"))) {
    const QString p = changed.value(QStringLiteral("ActiveProfile")).toString().trimmed();
    if (!p.isEmpty()) {
      m_powerProfileAvailable = true;
      m_powerProfile = p;
      emit powerProfileUpdated(m_powerProfile, true);
    }
  }
}

bool DBusEngine::setPowerProfile(const QString& profile) {
  if (profile.isEmpty() || !QDBusConnection::systemBus().isConnected()) return false;

  dbusSetPropAsync(
      this, kPowerProfilesSvc, kPowerProfilesPath, kPowerProfilesSvc,
      QStringLiteral("ActiveProfile"), profile,
      [this, profile](const QDBusPendingReply<>& reply) {
        if (!reply.isError()) {
          m_powerProfile = profile;
          emit powerProfileUpdated(m_powerProfile, true);
        } else {
          refreshPowerProfile();
        }
      });
  return true;
}

void DBusEngine::setBluetoothEnabled(bool enabled) {
  if (!setRfkillBluetooth(!enabled)) {
    QProcess::startDetached(
        QStringLiteral("rfkill"),
        {enabled ? QStringLiteral("unblock") : QStringLiteral("block"), QStringLiteral("bluetooth")});
  }
  if (!QDBusConnection::systemBus().isConnected()) return;

  // Set BlueZ Adapter1.Powered directly too in case an adapter was unpowered without soft-block.
  dbusCallAsync<ManagedObjectMap>(
      this, kBluezSvc, QStringLiteral("/"), kObjectManagerIface,
      QStringLiteral("GetManagedObjects"), {}, -1,
      [enabled](const QDBusPendingReply<ManagedObjectMap>& reply) {
        if (reply.isError()) return;
        const ManagedObjectMap objs = reply.value();
        for (auto it = objs.constBegin(); it != objs.constEnd(); ++it) {
          if (!it.value().contains(QStringLiteral("org.bluez.Adapter1"))) continue;
          dbusSetPropAsync(kBluezSvc, it.key().path(), QStringLiteral("org.bluez.Adapter1"),
                           QStringLiteral("Powered"), enabled);
        }
      });
}

void DBusEngine::forgetBluetoothDevice(const QString& address) {
  const QString target = address.trimmed().toUpper();
  if (target.isEmpty() || !QDBusConnection::systemBus().isConnected()) return;

  dbusCallAsync<ManagedObjectMap>(
      this, kBluezSvc, QStringLiteral("/"), kObjectManagerIface,
      QStringLiteral("GetManagedObjects"), {}, -1,
      [target](const QDBusPendingReply<ManagedObjectMap>& reply) {
        if (reply.isError()) return;
        const ManagedObjectMap objs = reply.value();
        for (auto it = objs.constBegin(); it != objs.constEnd(); ++it) {
          const auto devIt = it.value().constFind(QStringLiteral("org.bluez.Device1"));
          if (devIt == it.value().constEnd()) continue;
          if (devIt.value().value(QStringLiteral("Address")).toString().toUpper() != target) continue;
          const QString adapterPath = devIt.value().value(QStringLiteral("Adapter")).value<QDBusObjectPath>().path();
          if (adapterPath.isEmpty()) continue;
          dbusSendAsync(kBluezSvc, adapterPath, QStringLiteral("org.bluez.Adapter1"),
                        QStringLiteral("RemoveDevice"), {QVariant::fromValue(it.key())});
          return;
        }
      });
}

void DBusEngine::ensureAgentRegistered() {
  if (m_agentRegistered) return;
  QDBusConnection bus = QDBusConnection::systemBus();
  if (!bus.isConnected()) return;

  if (!m_agent) m_agent = new BluezAgentObject(this);
  bus.registerObject(kAgentPath, m_agent, QDBusConnection::ExportScriptableSlots);

  QDBusMessage reg = QDBusMessage::createMethodCall(
      kBluezSvc, QStringLiteral("/org/bluez"),
      QStringLiteral("org.bluez.AgentManager1"), QStringLiteral("RegisterAgent"));
  reg << QVariant::fromValue(QDBusObjectPath(kAgentPath)) << QStringLiteral("KeyboardDisplay");
  bus.call(reg, QDBus::Block, 1000);

  dbusSendAsync(kBluezSvc, QStringLiteral("/org/bluez"),
                QStringLiteral("org.bluez.AgentManager1"), QStringLiteral("RequestDefaultAgent"),
                {QVariant::fromValue(QDBusObjectPath(kAgentPath))});
  m_agentRegistered = true;
}

void DBusEngine::deliverAgentPrompt(const QString& type, const QString& passkey) {
  emit bluetoothPairPrompt(m_pairingAddress, type, passkey);
}

void DBusEngine::completePendingAgentPrompt(bool accept, const QString& text) {
  if (!m_hasPendingAgentMsg) return;
  m_hasPendingAgentMsg = false;
  QDBusConnection bus = QDBusConnection::systemBus();
  if (!bus.isConnected()) return;

  if (!accept) {
    bus.send(m_pendingAgentMsg.createErrorReply(QStringLiteral("org.bluez.Error.Rejected"), QStringLiteral("Rejected")));
    return;
  }

  if (m_pendingPromptType == QStringLiteral("pin")) {
    if (text.isEmpty()) {
      bus.send(m_pendingAgentMsg.createErrorReply(QStringLiteral("org.bluez.Error.Rejected"), QStringLiteral("Empty PIN")));
    } else {
      bus.send(m_pendingAgentMsg.createReply(text));
    }
  } else if (m_pendingPromptType == QStringLiteral("passkey")) {
    bool ok = false;
    const uint pk = text.toUInt(&ok);
    if (!ok) {
      bus.send(m_pendingAgentMsg.createErrorReply(QStringLiteral("org.bluez.Error.Rejected"), QStringLiteral("Invalid passkey")));
    } else {
      bus.send(m_pendingAgentMsg.createReply(pk));
    }
  } else {
    bus.send(m_pendingAgentMsg.createReply());
  }
}

void DBusEngine::unregisterAgent() {
  if (!m_agentRegistered) return;
  QDBusConnection bus = QDBusConnection::systemBus();
  if (bus.isConnected()) {
    dbusSendAsync(kBluezSvc, QStringLiteral("/org/bluez"),
                  QStringLiteral("org.bluez.AgentManager1"), QStringLiteral("UnregisterAgent"),
                  {QVariant::fromValue(QDBusObjectPath(kAgentPath))});
    bus.unregisterObject(kAgentPath);
  }
  m_agentRegistered = false;
}

void DBusEngine::finishPair(bool success, const QString& error) {
  ++m_pairSeq;
  m_pairTimer.stop();
  const QString addr = m_pairingAddress;
  m_pairingAddress.clear();
  m_pairingDevPath.clear();
  unregisterAgent();
  emit bluetoothPairFinished(addr, success, error);
}

void DBusEngine::onPairTimeout() {
  completePendingAgentPrompt(false, QString());
  if (!m_pairingDevPath.isEmpty()) {
    dbusSendAsync(kBluezSvc, m_pairingDevPath, QStringLiteral("org.bluez.Device1"),
                  QStringLiteral("CancelPairing"));
  }
  finishPair(false, QStringLiteral("Pairing timed out"));
}

void DBusEngine::pairBluetoothDevice(const QString& address) {
  const QString target = address.trimmed().toUpper();
  if (target.isEmpty()) return;
  if (!QDBusConnection::systemBus().isConnected()) {
    emit bluetoothPairFinished(target, false, QStringLiteral("D-Bus unavailable"));
    return;
  }

  ++m_pairSeq;
  const uint64_t seq = m_pairSeq;
  completePendingAgentPrompt(false, QString());
  if (!m_pairingDevPath.isEmpty()) {
    dbusSendAsync(kBluezSvc, m_pairingDevPath, QStringLiteral("org.bluez.Device1"),
                  QStringLiteral("CancelPairing"));
  }
  m_pairTimer.stop();
  m_pairingAddress.clear();
  m_pairingDevPath.clear();

  ensureAgentRegistered();
  m_pairingAddress = target;
  m_pairTimer.start();

  dbusCallAsync<ManagedObjectMap>(
      this, kBluezSvc, QStringLiteral("/"), kObjectManagerIface,
      QStringLiteral("GetManagedObjects"), {}, -1,
      [this, seq, target](const QDBusPendingReply<ManagedObjectMap>& reply) {
        if (seq != m_pairSeq || m_pairingAddress != target) return;
        QString devPath = QStringLiteral("/org/bluez/hci0/dev_") + QString(target).replace(QLatin1Char(':'), QLatin1Char('_'));
        if (!reply.isError()) {
          const ManagedObjectMap objs = reply.value();
          for (auto it = objs.constBegin(); it != objs.constEnd(); ++it) {
            const auto devIt = it.value().constFind(QStringLiteral("org.bluez.Device1"));
            if (devIt != it.value().constEnd() &&
                devIt.value().value(QStringLiteral("Address")).toString().toUpper() == target) {
              devPath = it.key().path();
              break;
            }
          }
        }
        m_pairingDevPath = devPath;

        dbusCallAsync<>(
            this, kBluezSvc, devPath, QStringLiteral("org.bluez.Device1"),
            QStringLiteral("Pair"), {}, 35000,
            [this, seq, target, devPath](const QDBusPendingReply<>& pr) {
              if (seq != m_pairSeq || m_pairingAddress != target) return;
              if (pr.isError() && !pr.error().name().contains(QStringLiteral("AlreadyExists"))) {
                finishPair(false, pr.error().message());
                return;
              }
              dbusSetPropAsync(kBluezSvc, devPath, QStringLiteral("org.bluez.Device1"),
                               QStringLiteral("Trusted"), true);
              dbusCallAsync<>(
                  this, kBluezSvc, devPath, QStringLiteral("org.bluez.Device1"),
                  QStringLiteral("Connect"), {}, 20000,
                  [this, seq, target](const QDBusPendingReply<>& cr) {
                    if (seq != m_pairSeq || m_pairingAddress != target) return;
                    if (cr.isError()) finishPair(false, cr.error().message());
                    else finishPair(true, QString());
                  });
            });
      });
}

void DBusEngine::confirmBluetoothPair(const QString& response) {
  const QString r = response.trimmed();
  const bool accept = !(r.compare(QStringLiteral("no"), Qt::CaseInsensitive) == 0 ||
                        r.compare(QStringLiteral("n"), Qt::CaseInsensitive) == 0);
  completePendingAgentPrompt(accept, r);
}

void DBusEngine::cancelBluetoothPair() {
  completePendingAgentPrompt(false, QString());
  if (!m_pairingDevPath.isEmpty()) {
    dbusSendAsync(kBluezSvc, m_pairingDevPath, QStringLiteral("org.bluez.Device1"),
                  QStringLiteral("CancelPairing"));
  }
  if (!m_pairingAddress.isEmpty()) finishPair(false, QStringLiteral("Canceled"));
}

void DBusEngine::refreshWifiBand(bool force) {
  if (!m_started) start();
  if (!QDBusConnection::systemBus().isConnected()) return;

  const uint64_t seq = ++m_wifiBandSeq;
  findWifiDeviceAsync(
      this, true,
      [this, seq, force](const QString& wifiDevPath, const QString& activeConnPath, bool callError, const QString&) {
        if (seq != m_wifiBandSeq) return;
        if (callError) {
          m_hasWifiSnapshot = false;
          emit wifiBandUpdated(QString(), QStringLiteral("auto"), {});
          return;
        }
        if (wifiDevPath.isEmpty()) {
          m_hasWifiSnapshot = true;
          m_lastWifiDevPath.clear();
          m_lastActiveApPath.clear();
          m_lastActiveConnPath.clear();
          updateNmWatches(QString(), QString());
          emit wifiBandUpdated(QString(), QStringLiteral("auto"), {});
          return;
        }

        updateNmWatches(wifiDevPath, activeConnPath);

        dbusGetPropAsync(
            this, kNmSvc, wifiDevPath, kNmWirelessIface, QStringLiteral("ActiveAccessPoint"),
            [this, seq, force, wifiDevPath, activeConnPath](const QVariant& apVar, bool) {
              if (seq != m_wifiBandSeq) return;
              const QString activeApPath = apVar.value<QDBusObjectPath>().path();

              // Skip expensive GetAllAccessPoints scan on idle RSSI/bitrate fluctuations
              if (!force && m_hasWifiSnapshot &&
                  wifiDevPath == m_lastWifiDevPath &&
                  activeApPath == m_lastActiveApPath &&
                  activeConnPath == m_lastActiveConnPath) {
                return;
              }

              m_hasWifiSnapshot = true;
              m_lastWifiDevPath = wifiDevPath;
              m_lastActiveApPath = activeApPath;
              m_lastActiveConnPath = activeConnPath;

              struct BandScanState {
                int pending = 0;
                QString currentBand;
                QString selectedBand = QStringLiteral("auto");
                QSet<QString> bandsSet;
              };
              auto state = std::make_shared<BandScanState>();
              auto maybeEmit = [this, seq](const std::shared_ptr<BandScanState>& st) {
                if (seq != m_wifiBandSeq || st->pending > 0) return;
                QStringList available = st->bandsSet.values();
                std::sort(available.begin(), available.end(), [](const QString& a, const QString& b) {
                  return a.toDouble() < b.toDouble();
                });
                emit wifiBandUpdated(st->currentBand, st->selectedBand, available);
              };

              const bool hasAp = !activeApPath.isEmpty() && activeApPath != QStringLiteral("/");
              const bool hasConn = !activeConnPath.isEmpty() && activeConnPath != QStringLiteral("/");
              state->pending = (hasAp ? 1 : 0) + (hasConn ? 1 : 0);
              if (state->pending == 0) {
                maybeEmit(state);
                return;
              }

              if (hasAp) {
                dbusGetAllPropsAsync(
                    this, kNmSvc, activeApPath, QStringLiteral("org.freedesktop.NetworkManager.AccessPoint"),
                    [this, seq, wifiDevPath, state, maybeEmit](const QVariantMap& props, bool ok) {
                      if (seq != m_wifiBandSeq) return;
                      QByteArray activeSsid;
                      if (ok) {
                        const uint freq = props.value(QStringLiteral("Frequency")).toUInt();
                        activeSsid = props.value(QStringLiteral("Ssid")).toByteArray();
                        state->currentBand = bandForFrequency(freq);
                        if (!state->currentBand.isEmpty()) state->bandsSet.insert(state->currentBand);
                      }
                      if (activeSsid.isEmpty()) {
                        --state->pending;
                        maybeEmit(state);
                        return;
                      }
                      dbusCallAsync<QList<QDBusObjectPath>>(
                          this, kNmSvc, wifiDevPath, kNmWirelessIface,
                          QStringLiteral("GetAllAccessPoints"), {}, -1,
                          [this, seq, activeSsid, state, maybeEmit](const QDBusPendingReply<QList<QDBusObjectPath>>& apsReply) {
                            if (seq != m_wifiBandSeq) return;
                            if (apsReply.isError() || apsReply.value().isEmpty()) {
                              --state->pending;
                              maybeEmit(state);
                              return;
                            }
                            hyprvibe::dbusGather<QVariantMap>(
                                objectPathStrings(apsReply.value()),
                                [this](const QString& apPath, auto&& done) {
                                  dbusGetAllPropsAsync(
                                      this, kNmSvc, apPath,
                                      QStringLiteral("org.freedesktop.NetworkManager.AccessPoint"),
                                      std::forward<decltype(done)>(done));
                                },
                                [this, seq, activeSsid, state, maybeEmit](const QStringList&,
                                                                          const QMap<QString, QVariantMap>& apPropsMap) {
                                  if (seq != m_wifiBandSeq) return;
                                  for (auto it = apPropsMap.constBegin(); it != apPropsMap.constEnd(); ++it) {
                                    if (it.value().value(QStringLiteral("Ssid")).toByteArray() == activeSsid) {
                                      const QString b = bandForFrequency(
                                          it.value().value(QStringLiteral("Frequency")).toUInt());
                                      if (!b.isEmpty()) state->bandsSet.insert(b);
                                    }
                                  }
                                  --state->pending;
                                  maybeEmit(state);
                                });
                          });
                    });
              }

              if (hasConn) {
                dbusGetPropAsync(
                    this, kNmSvc, activeConnPath, kNmActiveIface, QStringLiteral("Connection"),
                    [this, seq, state, maybeEmit](const QVariant& connVar, bool ok) {
                      if (seq != m_wifiBandSeq) return;
                      const QString connPath = ok ? connVar.value<QDBusObjectPath>().path() : QString();
                      if (connPath.isEmpty() || connPath == QStringLiteral("/")) {
                        --state->pending;
                        maybeEmit(state);
                        return;
                      }
                      dbusCallAsync<NmSettingsMap>(
                          this, kNmSvc, connPath, kNmConnIface, QStringLiteral("GetSettings"), {}, -1,
                          [this, seq, state, maybeEmit](const QDBusPendingReply<NmSettingsMap>& settingsReply) {
                            if (seq != m_wifiBandSeq) return;
                            if (!settingsReply.isError()) {
                              const QString rawBand = settingsReply.value()
                                                          .value(QStringLiteral("802-11-wireless"))
                                                          .value(QStringLiteral("band")).toString();
                              state->selectedBand = uiBandFromNm(rawBand);
                            }
                            --state->pending;
                            maybeEmit(state);
                          });
                    });
              }
            });
      });
}

void DBusEngine::setWifiBand(const QString& targetBand) {
  if (!m_started) start();
  if (!QDBusConnection::systemBus().isConnected()) {
    emit wifiBandSetFinished(false, QStringLiteral("D-Bus unavailable"));
    return;
  }

  const uint64_t seq = ++m_wifiBandSetSeq;
  const QString desiredNm = nmBandFromUi(targetBand);

  findWifiDeviceAsync(
      this, true,
      [this, seq, desiredNm](const QString& wifiDevPath, const QString& activeConnObjPath,
                             bool callError, const QString& err) {
        if (seq != m_wifiBandSetSeq) return;
        if (callError) {
          emit wifiBandSetFinished(false, err);
          return;
        }
        if (wifiDevPath.isEmpty() || activeConnObjPath.isEmpty() ||
            activeConnObjPath == QLatin1String("/")) {
          emit wifiBandSetFinished(false, QStringLiteral("No active Wi-Fi connection"));
          return;
        }

        dbusGetPropAsync(
            this, kNmSvc, activeConnObjPath, kNmActiveIface, QStringLiteral("Connection"),
            [this, seq, desiredNm, wifiDevPath](const QVariant& connVar, bool ok) {
              if (seq != m_wifiBandSetSeq) return;
              const QString connPath = ok ? connVar.value<QDBusObjectPath>().path() : QString();
              if (connPath.isEmpty() || connPath == QLatin1String("/")) {
                emit wifiBandSetFinished(false, QStringLiteral("No connection profile"));
                return;
              }

              dbusCallAsync<NmSettingsMap>(
                  this, kNmSvc, connPath, kNmConnIface, QStringLiteral("GetSettings"), {}, 5000,
                  [this, seq, desiredNm, connPath, wifiDevPath](const QDBusPendingReply<NmSettingsMap>& settingsReply) {
                    if (seq != m_wifiBandSetSeq) return;
                    if (settingsReply.isError()) {
                      emit wifiBandSetFinished(false, settingsReply.error().message());
                      return;
                    }

                    NmSettingsMap prevSettings = settingsReply.value();
                    NmSettingsMap nextSettings = prevSettings;
                    QVariantMap wireless = nextSettings.value(QStringLiteral("802-11-wireless"));
                    if (wireless.value(QStringLiteral("band")).toString() == desiredNm) {
                      emit wifiBandSetFinished(true, QString());
                      return;
                    }
                    if (desiredNm.isEmpty()) wireless.remove(QStringLiteral("band"));
                    else wireless.insert(QStringLiteral("band"), desiredNm);
                    nextSettings.insert(QStringLiteral("802-11-wireless"), wireless);

                    dbusCallAsync<>(
                        this, kNmSvc, connPath, kNmConnIface, QStringLiteral("Update"),
                        {QVariant::fromValue(nextSettings)}, 5000,
                        [this, seq, connPath, wifiDevPath, prevSettings](const QDBusPendingReply<>& ur) {
                          if (seq != m_wifiBandSetSeq) return;
                          if (ur.isError()) {
                            emit wifiBandSetFinished(false, ur.error().message());
                            return;
                          }
                          dbusCallAsync<QDBusObjectPath>(
                              this, kNmSvc, kNmPath, kNmSvc, QStringLiteral("ActivateConnection"),
                              {QVariant::fromValue(QDBusObjectPath(connPath)),
                               QVariant::fromValue(QDBusObjectPath(wifiDevPath)),
                               QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
                              15000,
                              [this, seq, connPath, prevSettings](const QDBusPendingReply<QDBusObjectPath>& ar) {
                                if (seq != m_wifiBandSetSeq) return;
                                if (ar.isError()) {
                                  dbusSendAsync(kNmSvc, connPath, kNmConnIface, QStringLiteral("Update"),
                                                {QVariant::fromValue(prevSettings)});
                                  emit wifiBandSetFinished(false, ar.error().message());
                                } else {
                                  refreshWifiBand(true);
                                  emit wifiBandSetFinished(true, QString());
                                }
                              });
                        });
                  });
            });
      });
}

void DBusEngine::clearPskWatch() {
  ++m_pskSeq;
  m_pskTimer.stop();
  if (!m_pskActivePath.isEmpty()) {
    QDBusConnection::systemBus().disconnect(
        kNmSvc, m_pskActivePath, kNmActiveIface, QStringLiteral("StateChanged"),
        this, SLOT(onPskActiveStateChanged(uint, uint)));
  }
  m_pskActivePath.clear();
  m_pskConnPath.clear();
  m_pskSsid.clear();
  m_pskCreatedNew = false;
  m_pskIsEnterprise = false;
  m_pskNeedsSave = false;
}

void DBusEngine::finishPskConnect(bool success, const QString& error) {
  const QString ssid = m_pskSsid;
  const QString connPath = m_pskConnPath;
  const bool createdNew = m_pskCreatedNew;
  const bool isEnterprise = m_pskIsEnterprise;
  const bool needsSave = m_pskNeedsSave;
  clearPskWatch();

  if (success && needsSave && !connPath.isEmpty() && connPath != QStringLiteral("/")) {
    dbusSendAsync(kNmSvc, connPath, kNmConnIface, QStringLiteral("Save"));
  } else if (!success && createdNew && !connPath.isEmpty() && connPath != QStringLiteral("/")) {
    dbusSendAsync(kNmSvc, connPath, kNmConnIface, QStringLiteral("Delete"));
  }
  if (success) refreshWifiBand(true);
  if (!ssid.isEmpty()) {
    if (isEnterprise) emit wifiEnterpriseFinished(ssid, success, error);
    else emit wifiPskFinished(ssid, success, error);
  }
}

void DBusEngine::onPskActiveStateChanged(uint state, uint reason) {
  if (m_pskSsid.isEmpty()) return;
  if (state == 2) {  // Activated
    finishPskConnect(true, QString());
  } else if (state == 4) {  // Deactivated
    finishPskConnect(false, nmActiveFailReason(reason));
  }
}

void DBusEngine::watchPskActivation(const QString& activePath) {
  if (activePath.isEmpty() || activePath == QStringLiteral("/")) {
    finishPskConnect(false, QStringLiteral("Failed to activate connection"));
    return;
  }
  QDBusConnection bus = QDBusConnection::systemBus();
  if (!m_pskActivePath.isEmpty()) {
    bus.disconnect(kNmSvc, m_pskActivePath, kNmActiveIface, QStringLiteral("StateChanged"),
                   this, SLOT(onPskActiveStateChanged(uint, uint)));
  }
  m_pskActivePath = activePath;
  bus.connect(kNmSvc, m_pskActivePath, kNmActiveIface, QStringLiteral("StateChanged"),
              this, SLOT(onPskActiveStateChanged(uint, uint)));
  m_pskTimer.start(25000);

  // Guard against fast activations finishing before StateChanged connects
  const uint64_t seq = m_pskSeq;
  dbusGetPropAsync(
      this, kNmSvc, m_pskActivePath, kNmActiveIface, QStringLiteral("State"),
      [this, seq](const QVariant& val, bool ok) {
        if (seq != m_pskSeq || m_pskSsid.isEmpty() || !ok) return;
        const uint curState = val.toUInt();
        if (curState == 2) finishPskConnect(true, QString());
        else if (curState == 4) finishPskConnect(false, nmActiveFailReason(0));
      });
}

void DBusEngine::updateAndActivateWifiProfile(uint64_t seq,
                                              const QString& connPath,
                                              const QString& wifiDevPath,
                                              const QMap<QString, QVariantMap>& nextSettings,
                                              bool allowFallbackToUpdate) {
  const QString method = allowFallbackToUpdate ? QStringLiteral("UpdateUnsaved") : QStringLiteral("Update");
  dbusCallAsync<>(
      this, kNmSvc, connPath, kNmConnIface, method, {QVariant::fromValue(nextSettings)}, 5000,
      [this, seq, connPath, wifiDevPath, nextSettings, allowFallbackToUpdate](const QDBusPendingReply<>& ur) {
        if (seq != m_pskSeq || m_pskSsid.isEmpty() || m_pskConnPath != connPath) return;
        if (ur.isError()) {
          if (allowFallbackToUpdate) {
            m_pskNeedsSave = false;
            updateAndActivateWifiProfile(seq, connPath, wifiDevPath, nextSettings, false);
            return;
          }
          finishPskConnect(false, ur.error().message());
          return;
        }
        m_pskNeedsSave = allowFallbackToUpdate;
        dbusCallAsync<QDBusObjectPath>(
            this, kNmSvc, kNmPath, kNmSvc, QStringLiteral("ActivateConnection"),
            {QVariant::fromValue(QDBusObjectPath(connPath)),
             QVariant::fromValue(QDBusObjectPath(wifiDevPath)),
             QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
            15000,
            [this, seq, connPath](const QDBusPendingReply<QDBusObjectPath>& ar) {
              if (seq != m_pskSeq || m_pskSsid.isEmpty() || m_pskConnPath != connPath) return;
              if (ar.isError()) finishPskConnect(false, ar.error().message());
              else watchPskActivation(ar.value().path());
            });
      });
}

void DBusEngine::connectWifiInternal(
    const QString& ssid,
    bool isEnterprise,
    int addTimeoutMs,
    std::function<QMap<QString, QVariantMap>(const QMap<QString, QVariantMap>&, bool)> buildProfile) {
  registerNmMetatypes();
  if (!m_started) start();
  if (!QDBusConnection::systemBus().isConnected()) {
    if (isEnterprise) emit wifiEnterpriseFinished(ssid, false, QStringLiteral("D-Bus unavailable"));
    else emit wifiPskFinished(ssid, false, QStringLiteral("D-Bus unavailable"));
    return;
  }

  clearPskWatch();
  m_pskSsid = ssid;
  m_pskIsEnterprise = isEnterprise;
  const uint64_t seq = m_pskSeq;
  const QByteArray ssidBytes = ssid.toUtf8();

  findWifiDeviceAsync(
      this, false,
      [this, seq, ssid, ssidBytes, addTimeoutMs, buildProfile = std::move(buildProfile)](
          const QString& wifiDevPath, const QString&, bool, const QString& err) mutable {
        if (seq != m_pskSeq || m_pskSsid != ssid) return;
        if (wifiDevPath.isEmpty()) {
          finishPskConnect(false, err.isEmpty() ? QStringLiteral("No Wi-Fi adapter") : err);
          return;
        }
        findSavedWifiConnectionAsync(
            this, ssidBytes,
            [this, seq, ssid, wifiDevPath, addTimeoutMs, buildProfile = std::move(buildProfile)](
                const QString& existingConnPath, const NmSettingsMap& existingSettings) {
              if (seq != m_pskSeq || m_pskSsid != ssid) return;
              if (!existingConnPath.isEmpty()) {
                m_pskCreatedNew = false;
                m_pskConnPath = existingConnPath;
                const NmSettingsMap next = buildProfile(existingSettings, /*isNew=*/false);
                updateAndActivateWifiProfile(seq, existingConnPath, wifiDevPath, next, true);
                return;
              }

              m_pskCreatedNew = true;
              m_pskConnPath.clear();
              const NmSettingsMap settings = buildProfile(NmSettingsMap{}, /*isNew=*/true);
              dbusCallAsync<QDBusObjectPath, QDBusObjectPath>(
                  this, kNmSvc, kNmPath, kNmSvc, QStringLiteral("AddAndActivateConnection"),
                  {QVariant::fromValue(settings),
                   QVariant::fromValue(QDBusObjectPath(wifiDevPath)),
                   QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
                  addTimeoutMs,
                  [this, seq, ssid](const QDBusPendingReply<QDBusObjectPath, QDBusObjectPath>& reply) {
                    if (seq != m_pskSeq || m_pskSsid != ssid) return;
                    if (reply.isError()) {
                      finishPskConnect(false, reply.error().message());
                      return;
                    }
                    m_pskConnPath = reply.argumentAt<0>().path();
                    watchPskActivation(reply.argumentAt<1>().path());
                  });
            });
      });
}

void DBusEngine::connectWifiPsk(const QString& ssid, const QString& password, const QString& keyMgmt) {
  if (ssid.isEmpty() || !isValidWifiPsk(password)) {
    emit wifiPskFinished(ssid, false, QStringLiteral("Passphrase must be 8–63 characters"));
    return;
  }
  connectWifiInternal(
      ssid, /*isEnterprise=*/false, /*addTimeoutMs=*/15000,
      [ssid, password, keyMgmt](const NmSettingsMap& base, bool isNew) {
        return buildWifiPskProfile(base, ssid, password, keyMgmt, isNew);
      });
}

void DBusEngine::connectWifiEnterprise(const QString& ssid, const QString& identity, const QString& password) {
  if (ssid.isEmpty() || identity.isEmpty() || password.isEmpty()) {
    emit wifiEnterpriseFinished(ssid, false, QStringLiteral("Missing credentials"));
    return;
  }
  connectWifiInternal(
      ssid, /*isEnterprise=*/true, /*addTimeoutMs=*/20000,
      [ssid, identity, password](const NmSettingsMap& base, bool isNew) {
        return buildWifiEnterpriseProfile(base, ssid, identity, password, isNew);
      });
}
