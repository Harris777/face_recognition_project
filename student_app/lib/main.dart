import 'dart:io';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;

// Global variable to hold the list of available cameras
List<CameraDescription> cameras = [];

Future<void> main() async {
  // Ensure that plugin services are initialized
  WidgetsFlutterBinding.ensureInitialized();
  // Get a list of the available cameras on the device
  cameras = await availableCameras();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Student Verification',
      home: VerificationScreen(),
    );
  }
}

class VerificationScreen extends StatefulWidget {
  const VerificationScreen({super.key});

  @override
  _VerificationScreenState createState() => _VerificationScreenState();
}

class _VerificationScreenState extends State<VerificationScreen> {
  late CameraController _controller;
  late Future<void> _initializeControllerFuture;
  String _message = "Enter your ID and press Start";
  VerificationStep _currentStep = VerificationStep.initial;
  final TextEditingController _studentIdController = TextEditingController();
  XFile? _neutralFaceFile;

  @override
  void initState() {
    super.initState();
    // Use the front camera
    final frontCamera = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.front,
      orElse: () => cameras.first,
    );

    _controller = CameraController(
      frontCamera,
      ResolutionPreset.medium,
    );
    _initializeControllerFuture = _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    _studentIdController.dispose();
    super.dispose();
  }

  Future<void> _startVerification() async {
    if (_studentIdController.text.isEmpty) {
      setState(() {
        _message = "Please enter a student ID.";
      });
      return;
    }
    setState(() {
      _message = "Step 1: Look at the camera and hold still.";
      _currentStep = VerificationStep.takeNeutral;
    });
  }

  Future<void> _capturePhoto() async {
    try {
      await _initializeControllerFuture;
      final image = await _controller.takePicture();

      if (_currentStep == VerificationStep.takeNeutral) {
        setState(() {
          _neutralFaceFile = image;
          _message = "Great! Now, for Step 2: BLINK and hold.";
          _currentStep = VerificationStep.takeBlink;
        });
      } else if (_currentStep == VerificationStep.takeBlink) {
        setState(() {
          _message = "Processing... Please wait.";
          _currentStep = VerificationStep.verifying;
        });
        await _sendImagesForVerification(image);
      }
    } catch (e) {
      setState(() {
        _message = "Error capturing photo: $e";
        _currentStep = VerificationStep.initial;
      });
    }
  }

  Future<void> _sendImagesForVerification(XFile blinkFaceFile) async {
    if (_neutralFaceFile == null) return;

    // --- IMPORTANT ---
    // Replace YOUR_COMPUTER_IP with your computer's IP address on the network
    final uri = Uri.parse('http://192.168.175.41:8000/verify');
    var request = http.MultipartRequest('POST', uri)
      ..fields['student_id'] = _studentIdController.text
      ..files.add(await http.MultipartFile.fromPath(
        'neutral_face',
        _neutralFaceFile!.path,
        contentType: MediaType('image', 'jpeg'),
      ))
      ..files.add(await http.MultipartFile.fromPath(
        'blink_face',
        blinkFaceFile.path,
        contentType: MediaType('image', 'jpeg'),
      ));

    try {
      final response = await request.send();
      final responseBody = await response.stream.bytesToString();

      if (response.statusCode == 200) {
        setState(() {
          _message = "Success! Verification complete.";
        });
      } else {
        setState(() {
          _message = "Verification Failed: $responseBody";
        });
      }
    } catch (e) {
      setState(() {
        _message = "Network Error: Could not connect to the server.";
      });
    } finally {
      setState(() {
        _currentStep = VerificationStep.initial;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Student Verification')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // Camera Preview
            FutureBuilder<void>(
              future: _initializeControllerFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.done) {
                  return AspectRatio(
                    aspectRatio: 1,
                    child: ClipOval(child: CameraPreview(_controller)),
                  );
                } else {
                  return const Center(child: CircularProgressIndicator());
                }
              },
            ),
            const SizedBox(height: 20),
            // Message Display
            Text(_message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18)),
            const SizedBox(height: 20),
            // Input and Buttons
            if (_currentStep == VerificationStep.initial) ...[
              TextField(
                controller: _studentIdController,
                decoration: const InputDecoration(labelText: 'Student ID'),
              ),
              ElevatedButton(
                onPressed: _startVerification,
                child: const Text('Start Verification'),
              ),
            ] else if (_currentStep == VerificationStep.takeNeutral ||
                _currentStep == VerificationStep.takeBlink) ...[
              ElevatedButton(
                onPressed: _capturePhoto,
                child: const Text('Capture Photo'),
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green, foregroundColor: Colors.white),
              )
            ] else if (_currentStep == VerificationStep.verifying) ...[
              const CircularProgressIndicator(),
            ]
          ],
        ),
      ),
    );
  }
}

enum VerificationStep { initial, takeNeutral, takeBlink, verifying }