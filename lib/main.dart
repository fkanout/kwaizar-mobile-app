import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp();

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

  void _sendCredentials(String ssid, String password) async {
    try {
      if (_writeChar == null) return;
      final jsonStr = jsonEncode({"ssid": ssid, "password": password});
      await _writeChar!.write(utf8.encode(jsonStr));
      setState(() => status = "Credentials sent");
    } catch (e) {
      debugPrint("❌ Error sending credentials: $e");
      setState(() => status = "Failed to send credentials: $e");
      return;
    }
  }

  void _showWifiInput(Map<String, dynamic> network) {
    final ssid = network["ssid"];
    final controller = TextEditingController();

    showDialog(
      context: context,
      builder:
          (_) => AlertDialog(
            title: Text("Connect to $ssid"),
            content: TextField(
              controller: controller,
              obscureText: true,
              decoration: const InputDecoration(labelText: "Password"),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  _sendCredentials(ssid, controller.text.trim());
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
        Text("Status: $status"),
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
            ElevatedButton(
              onPressed: _scanForDevice,
              child: const Text("Scan for Bluetooth Devices"),
            ),
          ]),
          _step("Step 2: Connect to ESP32", [
            ElevatedButton(
              onPressed: _connectToDevice,
              child: const Text("Connect & Subscribe to Wi-Fi Notifications"),
            ),
          ]),
          _step("Step 3: Select Wi-Fi", [
            wifiList.isEmpty
                ? const Center(child: Text("Waiting for Wi-Fi list..."))
                : Expanded(
                  child: ListView.builder(
                    itemCount: wifiList.length,
                    itemBuilder: (context, index) {
                      final net = wifiList[index];
                      return ListTile(
                        title: Text(net['ssid']),
                        subtitle: Text("Signal: ${net['rssi']} dBm"),
                        trailing:
                            net['secured'] ? const Icon(Icons.lock) : null,
                        onTap: () => _showWifiInput(net),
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
            ElevatedButton(
              onPressed: () {
                if (_pageController.page! > 0) {
                  _pageController.previousPage(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                }
              },
              child: const Text("Back"),
            ),
            ElevatedButton(
              onPressed: () {
                if (_pageController.page! < 2) {
                  _pageController.nextPage(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                }
              },
              child: const Text("Next"),
            ),
          ],
        ),
      ),
    );
  }
}
