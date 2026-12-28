import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DatabaseService extends ChangeNotifier {
  static final DatabaseService instance = DatabaseService._internal();
  DatabaseService._internal() {
    _loadMockScanHistory();
    _initListener();
    fetchHaulers();
  }

  final SupabaseClient _client = Supabase.instance.client;

  // Local caching variables (for offline / blank database / graceful fallback)
  String? _cachedUserId;
  String _cachedName = 'Maria Clara';
  String _cachedEmail = 'maria.clara@example.com';
  String _cachedProvince = 'Metro Manila';
  String _cachedCity = 'Makati City';
  String _cachedBarangay = 'Brgy. San Lorenzo';
  int _cachedEcoPoints = 0;
  int _cachedScansCount = 0;
  int _cachedPickupsCount = 0;

  bool _isLoggedIn = false;
  bool get isLoggedIn => _isLoggedIn;
  String? get currentUserId => _cachedUserId;

  String get userName => _cachedName;
  String get userEmail => _cachedEmail;
  String get userProvince => _cachedProvince;
  String get userCity => _cachedCity;
  String get userBarangay => _cachedBarangay;
  String get completeAddress => '$_cachedBarangay, $_cachedCity, $_cachedProvince';

  int get ecoPoints => _cachedEcoPoints;
  int get scansCount => _cachedScansCount;
  int get pickupsCount => _cachedPickupsCount;

  List<Map<String, dynamic>> _scanHistory = [];
  List<Map<String, dynamic>> get scanHistory => _scanHistory;

  List<Map<String, dynamic>> _pickupHistory = [];
  List<Map<String, dynamic>> get pickupHistory => _pickupHistory;

  List<Map<String, dynamic>> _redeemedRewards = [];
  List<Map<String, dynamic>> get redeemedRewards => _redeemedRewards;

  final List<Map<String, dynamic>> _haulers = [];
  List<Map<String, dynamic>> get haulers => _haulers;

  final Map<String, List<Map<String, dynamic>>> _localChats = {};

  void _initListener() {
    try {
      _client.auth.onAuthStateChange.listen((data) async {
        final session = data.session;
        if (session != null) {
          _isLoggedIn = true;
          _cachedUserId = session.user.id;
          _cachedEmail = session.user.email ?? '';
          await fetchUserProfile();
          await fetchHaulers();
        } else {
          _isLoggedIn = false;
          _cachedUserId = null;
          notifyListeners();
        }
      });
    } catch (e) {
      debugPrint('Supabase Auth listener error: $e');
    }
  }

  Future<void> fetchUserProfile() async {
    if (_cachedUserId == null) return;
    try {
      final data = await _client
          .from('profiles')
          .select()
          .eq('id', _cachedUserId!)
          .single();

      _cachedName = data['full_name'] ?? 'Maria Clara';
      _cachedEcoPoints = data['eco_points'] ?? 0;

      await fetchScanHistory();
      await fetchPickupHistory();
    } catch (e) {
      debugPrint('Error fetching Supabase profile (using local mock): $e');
    }
    notifyListeners();
  }

  Future<void> fetchPickupHistory() async {
    if (_cachedUserId == null) return;
    try {
      final List<dynamic> data = await _client
          .from('pickups')
          .select()
          .eq('user_id', _cachedUserId!)
          .order('date', ascending: false);

      _pickupHistory = data.map((e) => {
        'barangay': e['barangay'] ?? _cachedBarangay,
        'date': e['date'] ?? 'Scheduled',
        'time': e['time'] ?? 'Morning Schedule',
        'paymentMethod': e['payment_method'] ?? 'Free (LGU)',
        'status': e['status'] ?? 'Scheduled',
      }).toList();
      _cachedPickupsCount = _pickupHistory.length;
    } catch (e) {
      debugPrint('Error fetching pickup history: $e');
    }
  }

  String _getCategoryForLabel(String label) {
    switch (label.toLowerCase()) {
      case 'battery':
        return 'Hazardous';
      case 'biological':
        return 'Organic';
      case 'cardboard':
      case 'glass':
      case 'metal':
      case 'paper':
      case 'plastic':
      case 'clothes':
      case 'shoes':
        return 'Recyclable';
      case 'trash':
      default:
        return 'Landfill';
    }
  }

  Future<void> fetchScanHistory() async {
    if (_cachedUserId == null) return;
    try {
      final List<dynamic> data = await _client
          .from('waste_logs')
          .select()
          .eq('user_id', _cachedUserId!)
          .order('scanned_at', ascending: false);

      _scanHistory = data.map((e) => {
        'name': e['label'],
        'category': e['category'] ?? _getCategoryForLabel(e['label'] ?? ''),
        'confidence': (e['confidence'] as num?)?.toDouble() ?? 0.0,
        'timestamp': DateTime.parse(e['scanned_at']),
        'points': (e['points_awarded'] as num?)?.toInt() ?? 10,
      }).toList();
      
      _cachedScansCount = _scanHistory.length;
    } catch (e) {
      debugPrint('Error fetching scan history: $e');
    }
  }

  Future<void> fetchHaulers() async {
    try {
      final List<dynamic> data = await _client
          .from('haulers')
          .select()
          .order('created_at', ascending: false);

      _haulers.clear();
      _haulers.addAll(data.map((e) => {
        'id': e['id'],
        'created_by': e['created_by'],
        'name': e['name'],
        'location': e['location_text'],
        'latitude': e['latitude'],
        'longitude': e['longitude'],
        'tag': e['garbage_type'],
        'purpose': e['purpose'],
        'status': e['availability'],
        'availability': e['availability'],
        'availability_status': e['status'],
      }));
      notifyListeners();
    } catch (e) {
      debugPrint('Error fetching haulers from Supabase: $e');
    }
  }

  Future<bool> signUp({
    required String name,
    required String email,
    required String password,
    required String province,
    required String city,
    required String barangay,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email,
        password: password,
      );
      if (response.user != null) {
        _cachedUserId = response.user!.id;
        _cachedName = name;
        _cachedEmail = email;
        _cachedProvince = province;
        _cachedCity = city;
        _cachedBarangay = barangay;
        _cachedEcoPoints = 0;
        _cachedScansCount = 0;
        _cachedPickupsCount = 0;
        _scanHistory = [];
        _isLoggedIn = true;

        try {
          await _client.from('profiles').upsert({
            'id': response.user!.id,
            'full_name': name,
            'eco_points': 0,
          });
        } catch (dbErr) {
          debugPrint('Supabase profile insert failed: $dbErr');
        }
        notifyListeners();
        return true;
      }
    } catch (e) {
      debugPrint('Auth signup failed: $e');
      rethrow;
    }
    return false;
  }

  Future<bool> logIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      if (response.user != null) {
        _isLoggedIn = true;
        _cachedUserId = response.user!.id;
        _cachedEmail = response.user!.email ?? email;

        try {
          String fallbackName = 'Maria Clara';
          if (email.contains('@')) {
            final prefix = email.split('@').first;
            fallbackName = prefix[0].toUpperCase() + prefix.substring(1);
          }
          await _client.from('profiles').upsert({
            'id': response.user!.id,
            'full_name': fallbackName,
            'eco_points': 0,
          });
        } catch (dbErr) {
          debugPrint('Silent profile upsert on login failed: $dbErr');
        }

        await fetchUserProfile();
        await fetchHaulers();
        notifyListeners();
        return true;
      }
    } catch (e) {
      debugPrint('Auth login failed: $e');
      rethrow;
    }
    return false;
  }

  Future<void> enableMockSession({
    String email = 'chami0@gmail.com',
    String name = 'Chami O.',
  }) async {
    _isLoggedIn = true;
    _cachedUserId = null; // null indicates offline bypass session
    _cachedEmail = email;
    _cachedName = name;
    _cachedProvince = 'Davao del Sur';
    _cachedCity = 'Davao City';
    _cachedBarangay = 'Buhangin';
    _cachedEcoPoints = 120;
    _cachedScansCount = 5;
    _cachedPickupsCount = 2;

    _scanHistory = [
      {
        'name': 'plastic',
        'category': 'Recyclable',
        'confidence': 0.94,
        'timestamp': DateTime.now().subtract(const Duration(hours: 2)),
        'points': 10,
      },
      {
        'name': 'cardboard',
        'category': 'Recyclable',
        'confidence': 0.88,
        'timestamp': DateTime.now().subtract(const Duration(days: 1)),
        'points': 10,
      },
      {
        'name': 'biological',
        'category': 'Organic',
        'confidence': 0.82,
        'timestamp': DateTime.now().subtract(const Duration(days: 2)),
        'points': 10,
      },
    ];
    _pickupHistory = [
      {
        'barangay': 'Buhangin Proper',
        'date': '2026-12-18',
        'time': '6:00 AM - 9:00 AM',
        'paymentMethod': 'Free (LGU-sponsored)',
        'status': 'Completed',
      },
      {
        'barangay': 'Buhangin Proper',
        'date': '2026-12-21',
        'time': '6:00 AM - 9:00 AM',
        'paymentMethod': 'Free (LGU-sponsored)',
        'status': 'Completed',
      },
    ];
    _redeemedRewards = [];
    notifyListeners();
  }

  Future<void> updateProfile({
    required String name,
    required String province,
    required String city,
    required String barangay,
  }) async {
    _cachedName = name;
    _cachedProvince = province;
    _cachedCity = city;
    _cachedBarangay = barangay;

    if (_cachedUserId != null) {
      try {
        await _client.from('profiles').update({
          'full_name': name,
        }).eq('id', _cachedUserId!);
      } catch (e) {
        debugPrint('Supabase profile update failed: $e');
      }
    }
    notifyListeners();
  }

  Future<void> logScan({
    required String name,
    required String category,
    required double confidence,
    int points = 10,
  }) async {
    _cachedEcoPoints += points;
    _cachedScansCount += 1;
    _scanHistory.insert(0, {
      'name': name,
      'category': category,
      'confidence': confidence,
      'timestamp': DateTime.now(),
      'points': points,
    });

    if (_cachedUserId != null) {
      try {
        await _client.from('waste_logs').insert({
          'user_id': _cachedUserId,
          'label': name,
          'category': category,
          'confidence': confidence,
          'points_awarded': points,
        });

        // Ecopoints are auto-incremented on profiles table via Postgres trigger.
        // Fetch fresh profile details from Supabase to sync client Ecopoints.
        await fetchUserProfile();
      } catch (e) {
        debugPrint('Supabase scan log sync failed: $e');
        rethrow;
      }
    }
    notifyListeners();
  }

  Future<void> addHauler(Map<String, dynamic> hauler) async {
    final localHauler = Map<String, dynamic>.from(hauler);
    localHauler.putIfAbsent(
      'id',
      () => 'local_${DateTime.now().millisecondsSinceEpoch}',
    );
    _haulers.insert(0, localHauler);
    notifyListeners();

    if (_cachedUserId != null) {
      try {
        double lat = 7.0706 + (hauler['name'].hashCode % 100 - 50) / 2000.0;
        double lng = 125.6178 + (hauler['name'].hashCode % 100 - 50) / 2000.0;
        final loc = hauler['location'].toString().toLowerCase();
        if (loc.contains('buhangin')) {
          lat = 7.0790; lng = 125.6200;
        } else if (loc.contains('toril')) {
          lat = 7.0167; lng = 125.5000;
        } else if (loc.contains('lanang')) {
          lat = 7.0980; lng = 125.6320;
        } else if (loc.contains('matina')) {
          lat = 7.0500; lng = 125.5900;
        } else if (loc.contains('quezon')) {
          lat = 7.0650; lng = 125.6100;
        }

        await _client.from('haulers').insert({
          'created_by': _cachedUserId!,
          'name': hauler['name'],
          'location_text': hauler['location'],
          'latitude': lat,
          'longitude': lng,
          'garbage_type': hauler['tag'],
          'purpose': hauler['purpose'],
          'availability': hauler['status'],
          'status': 'Open',
        });

        await fetchHaulers();
      } catch (e) {
        debugPrint('Supabase hauler insertion failed: $e');
      }
    }
  }

  Future<void> updateHauler(String id, Map<String, dynamic> updatedData) async {
    // Update local cache
    final index = _haulers.indexWhere((h) => h['id'] == id);
    if (index != -1) {
      _haulers[index] = {
        ..._haulers[index],
        ...updatedData,
      };
      notifyListeners();
    }

    if (_cachedUserId != null) {
      try {
        await _client.from('haulers').update({
          'name': updatedData['name'],
          'location_text': updatedData['location'],
          'garbage_type': updatedData['tag'],
          'purpose': updatedData['purpose'],
          'availability': updatedData['status'],
          'status': updatedData['availability_status'] ?? 'Open',
        }).eq('id', id);

        await fetchHaulers();
      } catch (e) {
        debugPrint('Supabase hauler update failed: $e');
      }
    }
  }

  Future<void> deleteHauler(String id) async {
    // Delete from local cache
    _haulers.removeWhere((h) => h['id'] == id);
    notifyListeners();

    if (_cachedUserId != null) {
      try {
        await _client.from('haulers').delete().eq('id', id);
        await fetchHaulers();
      } catch (e) {
        debugPrint('Supabase hauler deletion failed: $e');
      }
    }
  }

  Future<List<Map<String, dynamic>>> fetchChatMessages(String receiverId) async {
    final localMsgs = _localChats[receiverId] ?? [];
    if (_cachedUserId == null) {
      return localMsgs;
    }
    try {
      final List<dynamic> data = await _client
          .from('chat_messages')
          .select()
          .or('and(sender_id.eq.$_cachedUserId,receiver_id.eq.$receiverId),and(sender_id.eq.$receiverId,receiver_id.eq.$_cachedUserId)')
          .order('created_at', ascending: true);

      final dbMsgs = data.map((e) => {
        'text': e['message_text'],
        'isMe': e['sender_id'] == _cachedUserId,
        'time': _formatTimestamp(DateTime.parse(e['created_at'])),
      }).toList();

      if (dbMsgs.isNotEmpty) {
        return dbMsgs;
      }
      return localMsgs;
    } catch (e) {
      debugPrint('Error fetching chat messages, falling back to local: $e');
      return localMsgs;
    }
  }

  Future<void> sendChatMessage(String receiverId, String text, {String? haulerId}) async {
    final now = DateTime.now();
    final timeStr = _formatTimestamp(now);

    // Save locally first
    _localChats.putIfAbsent(receiverId, () => []).add({
      'text': text,
      'isMe': true,
      'time': timeStr,
    });
    notifyListeners();

    if (_cachedUserId == null) {
      _simulateReply(receiverId, text);
      return;
    }

    try {
      await _client.from('chat_messages').insert({
        'sender_id': _cachedUserId!,
        'receiver_id': receiverId,
        'message_text': text,
        'hauler_id': haulerId,
      });
    } catch (e) {
      debugPrint('Error sending chat message to Supabase (kept locally): $e');
      // Trigger a simulated reply if it failed to send (network/offline)
      _simulateReply(receiverId, text);
    }
  }

  void _simulateReply(String receiverId, String text) {
    Future.delayed(const Duration(milliseconds: 1500), () {
      String replyText = 'Sounds good! I can drop by your location. Please share your complete address so we can coordinate.';
      final lowerText = text.toLowerCase();
      if (lowerText.contains('kilo') || lowerText.contains('kg') || lowerText.contains('weight')) {
        replyText = 'Got it! That volume fits perfectly in my cargo. I will bring a weighing scale along.';
      } else if (lowerText.contains('point') || lowerText.contains('earn') || lowerText.contains('how much')) {
        replyText = 'We provide 10 EcoPoints per kilo of clean plastics. You will receive them instantly on pickup!';
      } else if (lowerText.contains('time') || lowerText.contains('schedule') || lowerText.contains('when')) {
        replyText = 'Saturday morning between 9:00 AM and 11:00 AM works best for me. Does that suit you?';
      }

      final replyNow = DateTime.now();
      final replyTimeStr = _formatTimestamp(replyNow);

      _localChats.putIfAbsent(receiverId, () => []).add({
        'text': replyText,
        'isMe': false,
        'time': replyTimeStr,
      });
      notifyListeners();
    });
  }

  Future<List<Map<String, dynamic>>> fetchChatThreads() async {
    // If offline / mock session
    if (_cachedUserId == null) {
      final List<Map<String, dynamic>> threads = [];
      
      // Prepopulate with mock threads for testing if no local threads exist
      if (!_localChats.containsKey('mock_hauler_1') && !_localChats.containsKey('Chami O.')) {
        _localChats['mock_hauler_1'] = [
          {
            'text': 'Hi, is this plastic collection still active?',
            'isMe': false,
            'time': '10:30 AM',
          },
          {
            'text': 'Yes, we collect every Friday morning!',
            'isMe': true,
            'time': '10:32 AM',
          }
        ];
        _localChats['Juan Dela Cruz'] = [
          {
            'text': 'Hello! Can I request a pickup for 15kg of cardboards?',
            'isMe': false,
            'time': 'Yesterday',
          }
        ];
      }

      _localChats.forEach((key, messages) {
        if (messages.isNotEmpty) {
          final lastMsg = messages.last;
          threads.add({
            'partnerId': key,
            'partnerName': key.startsWith('mock_') ? 'EcoCollector Barangay' : key,
            'lastMessage': lastMsg['text'],
            'time': lastMsg['time'],
            'isMe': lastMsg['isMe'],
          });
        }
      });

      return threads;
    }

    try {
      final List<dynamic> data = await _client
          .from('chat_messages')
          .select()
          .or('sender_id.eq.$_cachedUserId,receiver_id.eq.$_cachedUserId')
          .order('created_at', ascending: false);

      final Map<String, Map<String, dynamic>> threadMap = {};

      for (final msg in data) {
        final sender = msg['sender_id'] as String;
        final receiver = msg['receiver_id'] as String;
        final isMeSender = sender == _cachedUserId;
        final partnerId = isMeSender ? receiver : sender;

        if (!threadMap.containsKey(partnerId)) {
          threadMap[partnerId] = {
            'partnerId': partnerId,
            'partnerName': 'User ${partnerId.substring(0, 5)}', // Default fallback
            'lastMessage': msg['message_text'],
            'time': _formatTimestamp(DateTime.parse(msg['created_at'])),
            'isMe': isMeSender,
            'timestamp': DateTime.parse(msg['created_at']),
          };
        }
      }

      final threads = threadMap.values.toList();
      for (final thread in threads) {
        try {
          final profileData = await _client
              .from('profiles')
              .select('full_name')
              .eq('id', thread['partnerId'])
              .single();
          thread['partnerName'] = profileData['full_name'] ?? thread['partnerName'];
        } catch (_) {
          try {
            final haulerData = await _client
                .from('haulers')
                .select('name')
                .eq('created_by', thread['partnerId'])
                .limit(1);
            if (haulerData.isNotEmpty) {
              thread['partnerName'] = haulerData.first['name'];
            }
          } catch (_) {}
        }
      }

      return threads;
    } catch (e) {
      debugPrint('Error fetching chat threads: $e');
      final List<Map<String, dynamic>> threads = [];
      _localChats.forEach((key, messages) {
        if (messages.isNotEmpty) {
          final lastMsg = messages.last;
          threads.add({
            'partnerId': key,
            'partnerName': key.startsWith('mock_') ? 'EcoCollector Barangay' : key,
            'lastMessage': lastMsg['text'],
            'time': lastMsg['time'],
            'isMe': lastMsg['isMe'],
          });
        }
      });
      return threads;
    }
  }

  String _formatTimestamp(DateTime time) {
    final localTime = time.toLocal();
    final hour = localTime.hour;
    final minute = localTime.minute.toString().padLeft(2, '0');
    final period = hour >= 12 ? 'PM' : 'AM';
    final formattedHour = hour > 12 ? hour - 12 : (hour == 0 ? 12 : hour);
    return '$formattedHour:$minute $period';
  }

  Future<void> schedulePickup({
    required String barangay,
    required String date,
    required String time,
    required String paymentMethod,
  }) async {
    _cachedPickupsCount += 1;
    _cachedEcoPoints += 50;
    _pickupHistory.insert(0, {
      'barangay': barangay,
      'date': date,
      'time': time,
      'paymentMethod': paymentMethod,
      'status': 'Scheduled',
    });

    if (_cachedUserId != null) {
      try {
        await _client.from('pickups').insert({
          'user_id': _cachedUserId,
          'barangay': barangay,
          'date': date,
          'time': time,
          'payment_method': paymentMethod,
          'status': 'Scheduled',
        });

        await _client.from('profiles').update({
          'eco_points': _cachedEcoPoints,
        }).eq('id', _cachedUserId!);
      } catch (e) {
        debugPrint('Supabase pickup sync failed (kept local): $e');
      }
    }
    notifyListeners();
  }

  Future<bool> redeemPoints({
    required String title,
    required String partner,
    required int cost,
    String category = 'Reward',
  }) async {
    if (_cachedEcoPoints < cost) return false;
    _cachedEcoPoints -= cost;

    final code = 'ECO-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';
    _redeemedRewards.insert(0, {
      'title': title,
      'partner': partner,
      'cost': cost,
      'category': category,
      'code': code,
      'redeemedAt': DateTime.now(),
    });

    if (_cachedUserId != null) {
      try {
        await _client.from('profiles').update({
          'eco_points': _cachedEcoPoints,
        }).eq('id', _cachedUserId!);
      } catch (e) {
        debugPrint('Supabase points deduction sync failed (kept local): $e');
      }
    }
    notifyListeners();
    return true;
  }

  void _loadMockScanHistory() {
    _cachedEcoPoints = 0;
    _cachedScansCount = 0;
    _cachedPickupsCount = 0;
    _scanHistory = [];
    _pickupHistory = [];
    _redeemedRewards = [];
  }

  Future<void> logOut() async {
    try {
      await _client.auth.signOut();
    } catch (e) {
      debugPrint('Signout error: $e');
    }
    _cachedUserId = null;
    _isLoggedIn = false;
    _cachedName = 'Maria Clara';
    _cachedEmail = 'maria.clara@example.com';
    _cachedProvince = 'Metro Manila';
    _cachedCity = 'Makati City';
    _cachedBarangay = 'Brgy. San Lorenzo';
    _loadMockScanHistory();
    notifyListeners();
  }
}
