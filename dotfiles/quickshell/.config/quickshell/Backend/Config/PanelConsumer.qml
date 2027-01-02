import QtQuick

// Composable reference-counted panel consumer lease shared by Audio/Bluetooth/Network services.
QtObject {
  id: root

  property int count: 0
  readonly property bool open: count > 0

  signal acquired(int count)
  signal releasedAll()

  function acquire() {
    count += 1
    acquired(count)
  }

  function release() {
    if (count === 0) return
    count -= 1
    if (count === 0) releasedAll()
  }
}
