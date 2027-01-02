#pragma once

#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <QVector>
#include <cstdint>

// POSIX hardware & kernel telemetry engine (CPU, RAM, Backlight, MPD).
class TelemetryEngine {
public:
  TelemetryEngine() = default;

  QVariantMap sampleCpu(const QString& procRoot = QString(),
                        const QString& sysCpuRoot = QString());
  QVariantMap readMemory(const QString& meminfoPath = QString()) const;
  QVariantMap readBacklight(const QString& backlightRoot = QString()) const;
  bool setBacklightRaw(qint64 raw,
                       const QString& deviceName = QString(),
                       const QString& backlightRoot = QString(),
                       bool synchronous = false) const;
  bool setBacklightPercent(int percent,
                           const QString& backlightRoot = QString()) const;
  bool isMpdListening(const QString& procNetTcpPath = QString(),
                      const QString& runtimeDir = QString()) const;
  QVariantMap queryMpdStatus(const QString& runtimeDir = QString()) const;
  bool sendMpdCommand(const QString& action,
                      const QString& runtimeDir = QString()) const;

private:
  bool resolveBacklightDevice(const QString& backlightRoot,
                              const QString& preferredDevice,
                              QString& rootOut,
                              QString& devOut,
                              qint64& maxRawOut) const;
  void invalidateBacklightCache() const;
  int connectMpdSocket(const QString& runtimeDir) const;

  uint64_t m_prevCpuTotal = 0;
  uint64_t m_prevCpuIdle = 0;
  QVector<uint64_t> m_prevCoreTotals;
  QVector<uint64_t> m_prevCoreIdles;
  QString m_cachedSysCpuRoot;
  QStringList m_cpuCurFreqPaths;
  bool m_cpuPathsCached = false;
  double m_cachedMinGhz = 0.0;
  double m_cachedMaxGhz = 0.0;

  mutable QString m_cachedBlRoot;
  mutable QString m_cachedBlDevice;
  mutable qint64 m_cachedBlMaxRaw = 0;
};
