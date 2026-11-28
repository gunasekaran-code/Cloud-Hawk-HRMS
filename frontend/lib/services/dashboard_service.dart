import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart'; 
import '../models/employee_dashboard_model.dart';

class DashboardService {
  /// Fetches the live employee dashboard snapshot.
  Future<EmployeeDashboardData> fetchEmployeeDashboard(String token) async {
    final url = Uri.parse('${ApiConfig.normalizedBaseUrl}/dashboard/employee');
    
    final response = await http.get(
      url,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    if (response.statusCode == 200) {
      final decoded = json.decode(response.body);
      final dataPayload = decoded['data'] ?? decoded; 
      return EmployeeDashboardData.fromJson(dataPayload);
    } else {
      throw Exception('Failed to load dashboard data: ${response.statusCode}');
    }
  }

  /// Posts a check-in request to the backend
  Future<void> checkIn(String token) async {
    final url = Uri.parse('${ApiConfig.normalizedBaseUrl}/attendance/check-in');
    final response = await http.post(
      url,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception('Failed to check in: ${response.body}');
    }
  }

  /// Posts a check-out request to the backend
  Future<void> checkOut(String token) async {
    final url = Uri.parse('${ApiConfig.normalizedBaseUrl}/attendance/check-out');
    final response = await http.post(
      url,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    if (response.statusCode != 200) {
      throw Exception('Failed to check out: ${response.body}');
    }
  }
}