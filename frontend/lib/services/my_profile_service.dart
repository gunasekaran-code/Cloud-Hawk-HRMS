import 'dart:convert';
import 'dart:typed_data';

import '../models/my_profile_model.dart';
import 'api_client.dart';

/// Self-service profile calls. These use the existing `/profile` API routes.
class MyProfileService {
  MyProfileService({ApiClient? api}) : _api = api ?? ApiClient.instance;

  final ApiClient _api;

  Future<MyProfile> load() async =>
      MyProfile.fromJson(_map(await _api.get('/profile')));

  Future<MyProfile> update({
    required String fullName,
    required String phone,
    required String address,
    Uint8List? profilePhoto,
    String imageMimeType = 'image/jpeg',
  }) async {
    final data = await _api.put('/profile', {
      'full_name': fullName.trim(),
      'phone': phone.trim(),
      'address': address.trim(),
      if (profilePhoto != null)
        'profile_photo':
            'data:$imageMimeType;base64,${base64Encode(profilePhoto)}',
    });
    return MyProfile.fromJson(_map(data));
  }

  Future<void> enrollFace(List<double> descriptor) =>
      _api.post('/profile/face', {'descriptor': descriptor});

  Future<void> removeFace() => _api.delete('/profile/face');

  static Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};
}
