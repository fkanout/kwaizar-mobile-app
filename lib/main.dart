import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

/// this version can send the mosque uid from app

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ESP32 Wi-Fi Setup',
      theme: ThemeData.dark(),
      home: const SetupWorkflow(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class SetupWorkflow extends StatefulWidget {
  const SetupWorkflow({Key? key}) : super(key: key);
  @override
  State<SetupWorkflow> createState() => _SetupWorkflowState();
}

class _SetupWorkflowState extends State<SetupWorkflow> {
  final PageController _pageController = PageController();

  final String deviceName = "Kwaizar";
  final String serviceUUID = "b8b3f5a4-12d5-4d8f-9b6c-8a7f4c1e2d3f";
  final String notifyUUID = "b8b3f5a4-12d5-4d8f-9b6c-8a7f4c1e2d42";
  final String writeUUID = "b8b3f5a4-12d5-4d8f-9b6c-8a7f4c1e2d40";

  BluetoothDevice? _device;
  BluetoothCharacteristic? _notifyChar;
  BluetoothCharacteristic? _writeChar;

  List<Map<String, dynamic>> wifiList = [];
  String status = "Idle";

  // NEW: Mosque UUID controller
  final TextEditingController _mosqueUuidController = TextEditingController(
    text: "f9a51508-05b7-4324-a7e8-4acbc2893c02", // Default value
  );

  @override
  void dispose() {
    _mosqueUuidController.dispose();
    super.dispose();
  }

  void _scanForDevice() async {
    setState(() => status = "Scanning for devices...");
    FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));

    FlutterBluePlus.scanResults.listen((results) async {
      for (ScanResult r in results) {
        if (r.device.name == deviceName) {
          setState(() => status = "Found $deviceName");
          _device = r.device;
          FlutterBluePlus.stopScan();
          break;
        }
      }
    });
  }

  void _connectToDevice() async {
    try {
      if (_device == null) return;
      setState(() => status = "Connecting to device...");
      await _device!.connect(autoConnect: false);
      List<BluetoothService> services = await _device!.discoverServices();
      debugPrint("Services: $services");
      for (var service in services) {
        if (service.uuid.toString() == serviceUUID) {
          for (var char in service.characteristics) {
            if (char.uuid.toString() == notifyUUID) {
              _notifyChar = char;
            } else if (char.uuid.toString() == writeUUID) {
              _writeChar = char;
            }
          }
        }
      }

      if (_notifyChar != null) {
        await _notifyChar!.setNotifyValue(true);
        debugPrint("here_notifyChar");

        _notifyChar!.lastValueStream.listen((value) {
          try {
            if (value.isEmpty) {
              debugPrint("⚠️ Received empty BLE value");
              return;
            }

            final jsonStr = utf8.decode(value);
            debugPrint("🔹 Raw string: $jsonStr");

            final parsed = json.decode(jsonStr);

            if (parsed is List) {
              debugPrint("📶 Parsed Wi-Fi list");

              setState(() {
                wifiList = List<Map<String, dynamic>>.from(parsed);
                status = "Wi-Fi list received";
              });
            } else {
              debugPrint("⚠️ Unexpected JSON structure: $parsed");
            }
          } catch (e, stack) {
            debugPrint("❌ Error in BLE notify handler: $e");
            debugPrint("🔍 Stack: $stack");
          }
        });
        setState(() => status = "Connected and subscribed to notifications");
      } else {
        setState(() => status = "Connected but no notify characteristic found");
      }
    } catch (e) {
      debugPrint("❌ Error during connection: $e");
      setState(() => status = "Connection failed: $e");
      return;
    }
  }

  // UPDATED: Now includes mosque UUID
  void _sendCredentials(String ssid, String password) async {
    try {
      if (_writeChar == null) return;

      final mosqueUuid = _mosqueUuidController.text.trim();

      // Send JSON with ssid, password, and mosque_uuid
      final jsonStr = jsonEncode({
        "ssid": ssid,
        "password": password,
        "mosque_uuid": mosqueUuid,
      });

      debugPrint("📤 Sending: $jsonStr");
      await _writeChar!.write(utf8.encode(jsonStr));
      setState(() => status = "Credentials and Mosque UUID sent");
    } catch (e) {
      debugPrint("❌ Error sending credentials: $e");
      setState(() => status = "Failed to send credentials: $e");
      return;
    }
  }

  void _showWifiInput(Map<String, dynamic> network) {
    final ssid = network["ssid"];
    final passwordController = TextEditingController();

    showDialog(
      context: context,
      builder:
          (_) => AlertDialog(
            title: Text("Connect to $ssid"),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: passwordController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: "Wi-Fi Password",
                    prefixIcon: Icon(Icons.lock),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _mosqueUuidController,
                  decoration: const InputDecoration(
                    labelText: "Mosque UUID",
                    prefixIcon: Icon(Icons.mosque),
                    helperText: "MAWAQIT Mosque UUID",
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("Cancel"),
              ),
              ElevatedButton(
                onPressed: () {
                  _sendCredentials(ssid, passwordController.text.trim());
                  Navigator.pop(context);
                },
                child: const Text("Send"),
              ),
            ],
          ),
    );
  }

  Widget _step(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: const TextStyle(fontSize: 20)),
        const SizedBox(height: 16),
        ...children,
        const SizedBox(height: 16),
        Text("Status: $status", style: const TextStyle(fontSize: 14)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("ESP32 Wi-Fi Setup")),
      body: PageView(
        controller: _pageController,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _step("Step 1: Scan for ESP32", [
            ElevatedButton.icon(
              onPressed: _scanForDevice,
              icon: const Icon(Icons.bluetooth_searching),
              label: const Text("Scan for Bluetooth Devices"),
            ),
          ]),
          _step("Step 2: Connect to ESP32", [
            ElevatedButton.icon(
              onPressed: _connectToDevice,
              icon: const Icon(Icons.bluetooth_connected),
              label: const Text("Connect & Subscribe to Notifications"),
            ),
          ]),
          _step("Step 3: Select Wi-Fi", [
            // NEW: Mosque UUID input at the top
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: _mosqueUuidController,
                  decoration: const InputDecoration(
                    labelText: "Mosque UUID (MAWAQIT)",
                    prefixIcon: Icon(Icons.mosque),
                    border: OutlineInputBorder(),
                    helperText: "Enter your mosque UUID from MAWAQIT",
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              "Select a Wi-Fi Network:",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            wifiList.isEmpty
                ? const Expanded(
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text("Waiting for Wi-Fi list..."),
                      ],
                    ),
                  ),
                )
                : Expanded(
                  child: ListView.builder(
                    itemCount: wifiList.length,
                    itemBuilder: (context, index) {
                      final net = wifiList[index];
                      return Card(
                        child: ListTile(
                          leading: Icon(
                            Icons.wifi,
                            color: _getSignalColor(net['rssi']),
                          ),
                          title: Text(net['ssid']),
                          subtitle: Text("Signal: ${net['rssi']} dBm"),
                          trailing:
                              net['secured']
                                  ? const Icon(Icons.lock, color: Colors.amber)
                                  : const Icon(
                                    Icons.lock_open,
                                    color: Colors.green,
                                  ),
                          onTap: () => _showWifiInput(net),
                        ),
                      );
                    },
                  ),
                ),
          ]),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            ElevatedButton.icon(
              onPressed: () {
                if (_pageController.page! > 0) {
                  _pageController.previousPage(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                }
              },
              icon: const Icon(Icons.arrow_back),
              label: const Text("Back"),
            ),
            ElevatedButton.icon(
              onPressed: () {
                if (_pageController.page! < 2) {
                  _pageController.nextPage(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                }
              },
              icon: const Icon(Icons.arrow_forward),
              label: const Text("Next"),
            ),
          ],
        ),
      ),
    );
  }

  Color _getSignalColor(int rssi) {
    if (rssi > -50) return Colors.green;
    if (rssi > -70) return Colors.orange;
    return Colors.red;
  }
}
