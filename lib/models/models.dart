class CitizenProfile {
  final String userId;
  final String name;
  final String phone;

  CitizenProfile({
    required this.userId,
    required this.name,
    required this.phone,
  });

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'name': name,
    'phone': phone,
  };

  factory CitizenProfile.fromJson(Map<String, dynamic> json) => CitizenProfile(
    userId: json['userId'] ?? '',
    name: json['name'] ?? '',
    phone: json['phone'] ?? '',
  );
}

class EmergencyContact {
  final String name;
  final String phone;

  EmergencyContact({
    required this.name,
    required this.phone,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'phone': phone,
  };

  factory EmergencyContact.fromJson(Map<String, dynamic> json) => EmergencyContact(
    name: json['name'] ?? '',
    phone: json['phone'] ?? '',
  );
}

class OfficialAlert {
  final dynamic id;
  final String message;
  final String severity; // 'info', 'warning', 'critical'
  final DateTime timestamp;

  OfficialAlert({
    required this.id,
    required this.message,
    required this.severity,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'message': message,
    'severity': severity,
    'timestamp': timestamp.toIso8601String(),
  };

  static String normalizeSeverity(dynamic raw) {
    final s = (raw ?? 'info').toString().trim().toLowerCase();
    if (s == 'critical' || s == 'alta' || s == 'critico' || s == 'crítico') {
      return 'critical';
    }
    if (s == 'warning' || s == 'media' || s == 'advertencia') {
      return 'warning';
    }
    return 'info';
  }

  factory OfficialAlert.fromJson(Map<String, dynamic> json) {
    DateTime ts = DateTime.now();
    if (json['timestamp'] != null) {
      ts = DateTime.tryParse(json['timestamp'].toString()) ?? DateTime.now();
    } else if (json['created_at'] != null) {
      ts = DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now();
    }
    return OfficialAlert(
      id: json['id'] ?? DateTime.now().millisecondsSinceEpoch,
      message: json['message'] ?? json['details'] ?? '',
      severity: normalizeSeverity(json['severity'] ?? json['priority']),
      timestamp: ts,
    );
  }
}

class IncidentReportItem {
  final dynamic id;
  final String type;
  final String details;
  final String status;
  final DateTime createdAt;

  IncidentReportItem({
    required this.id,
    required this.type,
    required this.details,
    required this.status,
    required this.createdAt,
  });

  factory IncidentReportItem.fromJson(Map<String, dynamic> json) {
    DateTime ts = DateTime.now();
    if (json['created_at'] != null) {
      ts = DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now();
    }
    return IncidentReportItem(
      id: json['id'] ?? '',
      type: json['type'] ?? '',
      details: json['details'] ?? '',
      status: json['status'] ?? 'active',
      createdAt: ts,
    );
  }
}

class EmergencyNumberItem {
  final dynamic id;
  final String name;
  final String number;

  EmergencyNumberItem({
    required this.id,
    required this.name,
    required this.number,
  });

  factory EmergencyNumberItem.fromJson(Map<String, dynamic> json) => EmergencyNumberItem(
    id: json['id'] ?? '',
    name: json['name'] ?? '',
    number: json['number'] ?? '',
  );
}
