#pragma once

#include <QDBusContext>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QMap>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>
#include <cstdint>
#include <functional>
#include <memory>
#include <utility>

class BluezAgentObject;

namespace hyprvibe {

// Fan-out async gather over an ordered key list: collects successful results into a map
// and invokes `done(orderedKeys, results)` exactly once after all items settle.
template <typename T, typename FetchFn, typename DoneFn>
void dbusGather(const QStringList& keys, FetchFn&& fetch, DoneFn&& done) {
  if (keys.isEmpty()) {
    done(keys, QMap<QString, T>{});
    return;
  }
  struct State {
    int remaining = 0;
    QStringList orderedKeys;
    QMap<QString, T> results;
    std::function<void(const QStringList&, const QMap<QString, T>&)> onDone;
  };
  auto state = std::make_shared<State>();
  state->remaining = static_cast<int>(keys.size());
  state->orderedKeys = keys;
  state->onDone = std::forward<DoneFn>(done);
  for (qsizetype i = 0; i < state->orderedKeys.size(); ++i) {
    const QString key = state->orderedKeys.at(i);
    fetch(key, [state, key](const T& value, bool ok) {
      if (ok) state->results.insert(key, value);
      if (--state->remaining == 0) state->onDone(state->orderedKeys, state->results);
    });
  }
}

}  // namespace hyprvibe

// Native system DBus + /dev/rfkill backend for PowerProfiles, BlueZ Agent1 + power/remove,
// and NetworkManager Wi-Fi band / 802.1X EAP configuration.
// Eliminates `gdbus monitor`, `powerprofilesctl`, `hyprvibe-bluetooth-power`,
// `hyprvibe-bluetooth-device`, Python `hyprvibe-bluetooth-pair`, and `nmcli`/`iw` loops.
class DBusEngine : public QObject {
  Q_OBJECT

public:
  explicit DBusEngine(QObject* parent = nullptr);
  ~DBusEngine() override;

  void start();

  // Power profiles
  bool powerProfileAvailable() const { return m_powerProfileAvailable; }
  QString powerProfile() const { return m_powerProfile; }
  void refreshPowerProfile();
  bool setPowerProfile(const QString& profile);

  // Bluetooth (rfkill + BlueZ DBus + native Agent1)
  void setBluetoothEnabled(bool enabled);
  void forgetBluetoothDevice(const QString& address);
  void pairBluetoothDevice(const QString& address);
  void confirmBluetoothPair(const QString& response);
  void cancelBluetoothPair();

  // NetworkManager Wi-Fi band + PSK + Enterprise EAP
  void refreshWifiBand(bool force = true);
  void setWifiBand(const QString& targetBand);
  void connectWifiPsk(const QString& ssid,
                      const QString& password,
                      const QString& keyMgmt = QStringLiteral("wpa-psk"));
  void connectWifiEnterprise(const QString& ssid, const QString& identity, const QString& password);

  // Pure mappers & Wi-Fi profile builders (exposed for C++ unit tests & shared conversion)
  static QString bandForFrequency(uint mhz);
  static QString nmBandFromUi(const QString& uiBand);
  static QString uiBandFromNm(const QString& nmBand);
  static bool isValidWifiPsk(const QString& psk);
  static QString nmActiveFailReason(uint reason);
  static QMap<QString, QVariantMap> buildWifiPskProfile(const QMap<QString, QVariantMap>& base,
                                                        const QString& ssid,
                                                        const QString& password,
                                                        const QString& keyMgmt,
                                                        bool isNew);
  static QMap<QString, QVariantMap> buildWifiEnterpriseProfile(const QMap<QString, QVariantMap>& base,
                                                               const QString& ssid,
                                                               const QString& identity,
                                                               const QString& password,
                                                               bool isNew);

signals:
  void powerProfileUpdated(const QString& profile, bool available);
  void bluetoothPairPrompt(const QString& address, const QString& promptType, const QString& passkey);
  void bluetoothPairFinished(const QString& address, bool success, const QString& error);
  void wifiBandUpdated(const QString& currentBand, const QString& selectedBand, const QStringList& availableBands);
  void wifiBandSetFinished(bool success, const QString& error);
  void wifiPskFinished(const QString& ssid, bool success, const QString& error);
  void wifiEnterpriseFinished(const QString& ssid, bool success, const QString& error);

private slots:
  void onPowerProfilePropertiesChanged(const QString& iface, const QVariantMap& changed, const QStringList& invalidated);
  void onNmChanged();
  void onNmManagerPropertiesChanged(const QString& iface, const QVariantMap& changed, const QStringList& invalidated);
  void onNmWifiDevPropertiesChanged(const QString& iface, const QVariantMap& changed, const QStringList& invalidated);
  void onNmActiveConnPropertiesChanged(const QString& iface, const QVariantMap& changed, const QStringList& invalidated);
  void onNmDebounceTimeout();
  void onPskActiveStateChanged(uint state, uint reason);

private:
  friend class BluezAgentObject;

  void updateNmWatches(const QString& wifiDevPath, const QString& activeConnPath);
  void ensureAgentRegistered();
  void unregisterAgent();
  void finishPair(bool success, const QString& error);
  void deliverAgentPrompt(const QString& type, const QString& passkey);
  void completePendingAgentPrompt(bool accept, const QString& text);
  void onPairTimeout();
  void watchPskActivation(const QString& activePath);
  void clearPskWatch();
  void finishPskConnect(bool success, const QString& error);
  void updateAndActivateWifiProfile(uint64_t seq,
                                    const QString& connPath,
                                    const QString& wifiDevPath,
                                    const QMap<QString, QVariantMap>& nextSettings,
                                    bool allowFallbackToUpdate);
  void connectWifiInternal(
      const QString& ssid,
      bool isEnterprise,
      int addTimeoutMs,
      std::function<QMap<QString, QVariantMap>(const QMap<QString, QVariantMap>&, bool)> buildProfile);

  bool m_started = false;
  bool m_powerProfileAvailable = false;
  QString m_powerProfile = QStringLiteral("balanced");

  uint64_t m_wifiBandSeq = 0;
  uint64_t m_wifiBandSetSeq = 0;
  bool m_hasWifiSnapshot = false;
  QString m_lastWifiDevPath;
  QString m_lastActiveApPath;
  QString m_lastActiveConnPath;
  QString m_watchedWifiDevPath;
  QString m_watchedActiveConnPath;

  uint64_t m_pskSeq = 0;
  QString m_pskSsid;
  QString m_pskActivePath;
  QString m_pskConnPath;
  bool m_pskCreatedNew = false;
  bool m_pskIsEnterprise = false;
  bool m_pskNeedsSave = false;
  QTimer m_pskTimer;

  BluezAgentObject* m_agent = nullptr;
  bool m_agentRegistered = false;
  uint64_t m_pairSeq = 0;
  QString m_pairingAddress;
  QString m_pairingDevPath;
  bool m_hasPendingAgentMsg = false;
  QString m_pendingPromptType;
  QDBusMessage m_pendingAgentMsg;
  QTimer m_pairTimer;
  QTimer m_nmDebounce;
};

class BluezAgentObject : public QObject, protected QDBusContext {
  Q_OBJECT
  Q_CLASSINFO("D-Bus Interface", "org.bluez.Agent1")

public:
  explicit BluezAgentObject(DBusEngine* owner);

public Q_SLOTS:
  Q_SCRIPTABLE void Release();
  Q_SCRIPTABLE QString RequestPinCode(const QDBusObjectPath& device);
  Q_SCRIPTABLE uint RequestPasskey(const QDBusObjectPath& device);
  Q_SCRIPTABLE void DisplayPinCode(const QDBusObjectPath& device, const QString& pincode);
  Q_SCRIPTABLE void DisplayPasskey(const QDBusObjectPath& device, uint passkey, quint16 entered);
  Q_SCRIPTABLE void RequestConfirmation(const QDBusObjectPath& device, uint passkey);
  Q_SCRIPTABLE void RequestAuthorization(const QDBusObjectPath& device);
  Q_SCRIPTABLE void AuthorizeService(const QDBusObjectPath& device, const QString& uuid);
  Q_SCRIPTABLE void Cancel();

private:
  bool validatePairingDevice(const QDBusObjectPath& device,
                             const QString& rejectMsg = QStringLiteral("Unsolicited pairing request rejected"));
  bool beginDelayedPrompt(const QDBusObjectPath& device,
                          const QString& promptType,
                          const QString& passkey = QString());
  DBusEngine* m_owner = nullptr;
};
