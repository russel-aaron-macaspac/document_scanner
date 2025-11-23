import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart'; // For kIsWeb check
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
// Removed conditional dart:io/html import and use in-memory preview bytes instead

// ------------------------------------------------------------------
// CONFIGURATION
// ------------------------------------------------------------------

// 🚨 IMPORTANT: REPLACE WITH YOUR COMPUTER'S IP ADDRESS IF TESTING ON MOBILE
// - Web (Localhost): 'http://127.0.0.1:5000/ocr'
// - Android Emulator: 'http://10.0.2.2:5000/ocr'
// - Physical Device: 'http://192.168.x.x:5000/ocr' (Your PC's local IP)
const String kBackendUrl = 'http://127.0.0.1:5000/ocr';

// ------------------------------------------------------------------
// DOCUMENT CLASSIFICATION LOGIC (Client-Side)
// ------------------------------------------------------------------

String classifyDocument(String text) {
  final normalizedText = text.toLowerCase();
  String type = 'Miscellaneous Document';
  double confidence = 0.0;

  final keywords = {
    'Receipt/Invoice': [
      'total', 'tax', 'subtotal', 'invoice', 'amount due', 'vat',
      'change due', 'store', 'purchase', 'cashier', 'receipt', 'price'
    ],
    'Application/Official Form': [
      'date of birth', 'signature', 'address', 'phone', 'applicant name',
      'employer', 'i certify', 'form', 'enrollment', 'application', 'office use'
    ],
    'Document Requirement/Specification': [
      'requirement', 'specification', 'policy', 'mandate', 'guideline',
      'checklist', 'required documents', 'must be', 'itemized list'
    ],
    'Contract/Legal': [
      'agreement', 'party a', 'party b', 'witness', 'indemnify',
      'jurisdiction', 'terms and conditions', 'clause', 'signed', 'contract'
    ],
  };

  keywords.forEach((docType, keywordList) {
    int matches = 0;
    for (final keyword in keywordList) {
      if (normalizedText.contains(keyword)) {
        matches++;
      }
    }

    if (matches > 0) {
      double currentConfidence = matches / keywordList.length;
      if (currentConfidence > confidence) {
        confidence = currentConfidence;
        type = docType;
      }
    }
  });

  if (confidence < 0.10) {
    type = 'Miscellaneous Document';
    confidence = 0.0;
  }

  return '$type\n(Confidence: ${(confidence * 100).toStringAsFixed(0)}%)';
}

// ------------------------------------------------------------------
// FLUTTER APPLICATION
// ------------------------------------------------------------------

void main() {
  runApp(const DocumentScannerApp());
}

class DocumentScannerApp extends StatelessWidget {
  const DocumentScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Backend Connected Scanner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.indigo,
        fontFamily: 'Inter',
        useMaterial3: true,
      ),
      home: const DocumentScannerScreen(),
    );
  }
}

class DocumentScannerScreen extends StatefulWidget {
  const DocumentScannerScreen({super.key});

  @override
  State<DocumentScannerScreen> createState() => _DocumentScannerScreenState();
}

class _DocumentScannerScreenState extends State<DocumentScannerScreen> {
  String _ocrOutput = '';
  String _classificationResult = '--';
  String _statusMessage = 'Ready to upload.';
  bool _isProcessing = false;
  XFile? _pickedFile; 
  Uint8List? _previewBytes;

  final ImagePicker _picker = ImagePicker();

  /// 1. Pick Image
  Future<void> _pickAndUploadImage() async {
    try {
      final XFile? photo = await _picker.pickImage(source: ImageSource.gallery);
      if (photo == null) return;

      // Read preview bytes (works on web and mobile)
      final Uint8List bytes = await photo.readAsBytes();

      setState(() {
        _pickedFile = photo;
        _previewBytes = bytes;
        _ocrOutput = '';
        _classificationResult = '--';
        _statusMessage = 'Uploading to Backend...';
        _isProcessing = true;
      });

      // 2. Send to Backend
      await _uploadImageToBackend(photo);

    } catch (e) {
      setState(() {
        _statusMessage = 'Error: $e';
        _isProcessing = false;
      });
    }
  }

  /// 2. Upload Logic (Multipart Request)
  Future<void> _uploadImageToBackend(XFile file) async {
    try {
      // Create Multipart Request
      var request = http.MultipartRequest('POST', Uri.parse(kBackendUrl));
      
      // Get bytes (works on Web and Mobile)
      Uint8List fileBytes = await file.readAsBytes();
      
      // Add file to request
      request.files.add(
        http.MultipartFile.fromBytes(
          'image', // The key your backend expects
          fileBytes,
          filename: file.name,
        ),
      );

      // Send
      var streamedResponse = await request.send();
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        // Parse JSON response from Python
        final Map<String, dynamic> responseData = json.decode(response.body);
        
        if (responseData['status'] == 'success') {
          String extractedText = responseData['text'] ?? "";
          
          // 3. Classify Locally
          String classification = classifyDocument(extractedText);

          setState(() {
            _ocrOutput = extractedText;
            _classificationResult = classification;
            _statusMessage = 'Success!';
            _isProcessing = false;
          });
        } else {
          throw Exception(responseData['message'] ?? "Unknown backend error");
        }
      } else {
        throw Exception('Server failed with code ${response.statusCode}');
      }

    } catch (e) {
      setState(() {
        _statusMessage = 'Upload Failed: $e';
        _isProcessing = false;
      });
    }
  }

  Color _getClassificationColor(String result) {
    if (result.contains('Receipt') || result.contains('Form')) return Colors.green.shade700;
    if (result.contains('Requirement')) return Colors.orange.shade800;
    if (result.contains('Contract') || result.contains('Legal')) return Colors.red.shade700;
    return Colors.blueGrey.shade700;
  }

  @override
  Widget build(BuildContext context) {
    final bool isDesktop = MediaQuery.of(context).size.width > 800;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        title: const Text('Backend Document Scanner'),
        centerTitle: true,
        backgroundColor: Colors.white,
        elevation: 2,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(
              children: [
                const Icon(Icons.cloud_upload_outlined, size: 60, color: Colors.indigo),
                const SizedBox(height: 16),
                const Text(
                  'Upload to Server',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.black87),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Select a document. We will send it to your Python backend for OCR processing.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey, fontSize: 16),
                ),
                const SizedBox(height: 40),

                if (isDesktop) 
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _buildPreviewCard()),
                      const SizedBox(width: 24),
                      Expanded(child: _buildResultsColumn()),
                    ],
                  )
                else 
                  Column(
                    children: [
                      _buildPreviewCard(),
                      const SizedBox(height: 24),
                      _buildResultsColumn(),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isProcessing ? null : _pickAndUploadImage,
        label: Text(_isProcessing ? 'Uploading...' : 'Select Document'),
        icon: _isProcessing 
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)) 
          : const Icon(Icons.upload_file),
        backgroundColor: Colors.indigo,
      ),
    );
  }

  Widget _buildResultsColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildClassificationCard(),
        const SizedBox(height: 20),
        _buildOcrOutputCard(),
      ],
    );
  }

  Widget _buildPreviewCard() {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Container(
        padding: const EdgeInsets.all(20),
        height: 450,
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Preview', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 16),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.grey[50],
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300, style: BorderStyle.solid),
                ),
                child: _previewBytes != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(
                          _previewBytes!,
                          fit: BoxFit.contain,
                          errorBuilder: (ctx, err, stack) => const Center(child: Text("Error loading image preview")),
                        ),
                      )
                    : const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.image, size: 64, color: Colors.grey),
                            SizedBox(height: 16),
                            Text('No document selected', style: TextStyle(color: Colors.grey)),
                          ],
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClassificationCard() {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Document Type', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: _getClassificationColor(_classificationResult).withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _getClassificationColor(_classificationResult).withOpacity(0.3)),
              ),
              child: Text(
                _classificationResult,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: _getClassificationColor(_classificationResult),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Center(child: Text(_statusMessage, style: TextStyle(fontSize: 13, color: Colors.grey[600], fontStyle: FontStyle.italic))),
          ],
        ),
      ),
    );
  }

  Widget _buildOcrOutputCard() {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Extracted Data (From Backend)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 16),
            Container(
              height: 180,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Scrollbar(
                thumbVisibility: true,
                child: SingleChildScrollView(
                  child: Text(
                    _ocrOutput.isEmpty ? 'Waiting for server response...' : _ocrOutput,
                    style: TextStyle(
                      fontFamily: 'monospace', 
                      fontSize: 13, 
                      color: Colors.blueGrey.shade800
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}