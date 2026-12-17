
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

class PlayerEarnPage extends StatefulWidget {
  final String uid;
  final String token;
  final String referrerUid;
  const PlayerEarnPage({super.key, this.uid = '', this.token = '', this.referrerUid = ''});
  @override
  State<PlayerEarnPage> createState() => _PlayerEarnPageState();
}

class _PlayerEarnPageState extends State<PlayerEarnPage> {
  static const String referralCode = 'SKSAHID';
  static const String dbUrl = 'https://sk-esports-live-default-rtdb.asia-southeast1.firebasedatabase.app';
  static const Color green = Color(0xFF10B981);
  static const Color gold = Color(0xFFF59E0B);
  static const Color blue = Color(0xFF38BDF8);
  static const Color bg = Color(0xFF06090E);
  static const Color surface = Color(0xFF0D141F);
  static const Color raised = Color(0xFF131E2E);
  static const Color border = Color(0xFF1D2F45);
  static const Color muted = Color(0xFF94A3B8);

  int selected = 0;
  bool _loading = true, _applyingReferral = false, _requestingReferralReview = false;
  String _appliedCode = '', _referralStatus = 'NOT_APPLIED';
  String _depositStatus = 'WAITING_FOR_3_TAPJOY_TASKS', _rewardStatus = 'PENDING';
  String _referralReviewStatus = 'NOT_REQUESTED';
  String get _myReferralCode => widget.uid.isEmpty ? referralCode : 'SK${widget.uid}';
  final TextEditingController _referralInput = TextEditingController();
  final Map<String, int> _seconds = {};
  final Map<String, String> _claimStatus = {};
  final Map<String, Timer> _timers = {};

  static const List<Map<String, String>> _socialTasks = [
    {'id': 'telegram', 'title': 'Telegram Community', 'subtitle': '@SK_ESPORTSOFFICIAL', 'url': 'https://t.me/SK_ESPORTSOFFICIAL'},
    {'id': 'youtube', 'title': 'YouTube Channel', 'subtitle': 'SK Sahid YT', 'url': 'https://youtube.com/@sk_sahidyt'},
    {'id': 'instagram', 'title': 'Instagram Official', 'subtitle': 'SK Sahid YT 07', 'url': 'https://www.instagram.com/sksahidyt07/'},
  ];
  static const List<Map<String, String>> _videoTasks = [
    {'id': 'm416_clutch', 'title': 'M416 Glacier Clutch Montage', 'url': 'https://youtube.com/@sk_sahidyt'},
    {'id': 'custom_room', 'title': 'SK ESPORTS Custom Room Highlights', 'url': 'https://youtube.com/@sk_sahidyt'},
  ];

  String get _dailyKey {
    final now = DateTime.now().subtract(const Duration(hours: 5));
    return '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  @override
  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _referralInput.dispose();
    super.dispose();
  }

  Future<void> _loadState() async {
    if (widget.uid.isEmpty || widget.token.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final results = await Future.wait([
        http.get(Uri.parse('$dbUrl/users/${widget.uid}/referral.json?auth=${widget.token}')).timeout(const Duration(seconds: 15)),
        http.get(Uri.parse('$dbUrl/reward_requests/${widget.uid}.json?auth=${widget.token}')).timeout(const Duration(seconds: 15)),
        http.get(Uri.parse('$dbUrl/referral_review_requests/${widget.uid}.json?auth=${widget.token}')).timeout(const Duration(seconds: 15)),
      ]);
      final referralResponse = results[0];
      if (referralResponse.statusCode == 200 && referralResponse.body.trim() != 'null') {
        final raw = jsonDecode(referralResponse.body);
        if (raw is Map) {
          _appliedCode = (raw['code'] ?? '').toString();
          _referralStatus = (raw['status'] ?? 'PENDING').toString().toUpperCase();
          _depositStatus = (raw['depositStatus'] ?? 'WAITING_FOR_3_TAPJOY_TASKS').toString().toUpperCase();
          _rewardStatus = (raw['rewardStatus'] ?? 'PENDING').toString().toUpperCase();
        }
      }
      final reviewResponse = results[2];
      if (reviewResponse.statusCode == 200 && reviewResponse.body.trim() != 'null') {
        final review = jsonDecode(reviewResponse.body);
        if (review is Map) _referralReviewStatus = (review['status'] ?? 'PENDING').toString().toUpperCase();
      }
      final claimsResponse = results[1];
      if (claimsResponse.statusCode == 200 && claimsResponse.body.trim() != 'null') {
        final raw = jsonDecode(claimsResponse.body);
        if (raw is Map) {
          for (final entry in raw.entries) {
            if (entry.value is Map) {
              final request = Map<String, dynamic>.from(entry.value as Map);
              final taskId = (request['taskId'] ?? '').toString();
              if (taskId.isNotEmpty) _claimStatus[taskId] = (request['status'] ?? 'PENDING').toString().toUpperCase();
            }
          }
        }
      }
    } catch (_) {
      // A read failure never changes the player's wallet, profile, or reward status.
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _applyReferral() async {
    final code = _referralInput.text.trim().toUpperCase();
    String referrerUid = '';
    if (code == referralCode) { referrerUid = widget.referrerUid; }
    else if (code.startsWith('SK') && code.length > 2) { referrerUid = code.substring(2); }
    if (referrerUid.isEmpty || referrerUid == widget.uid) return info('Valid friend referral code enter karein. Self-referral allowed nahi hai.');
    if (widget.uid.isEmpty || widget.token.isEmpty) return info('Referral service abhi available nahi hai.');
    if (_appliedCode.isNotEmpty) return info('Referral code pehle hi apply ho chuka hai.');
    setState(() => _applyingReferral = true);
    try {
      final existing = await http.get(Uri.parse('$dbUrl/users/${widget.uid}/referral.json?auth=${widget.token}')).timeout(const Duration(seconds: 15));
      if (existing.statusCode != 200) throw Exception('Referral status verify nahi hua.');
      if (existing.body.trim() != 'null') throw Exception('Referral code pehle hi apply ho chuka hai.');
      final owner = await http.get(Uri.parse('$dbUrl/users/$referrerUid.json?auth=${widget.token}')).timeout(const Duration(seconds: 15));
      if (owner.statusCode != 200 || owner.body.trim() == 'null') throw Exception('Referral code owner account nahi mila.');
      final referral = <String, dynamic>{'code': code, 'referrerUid': referrerUid, 'referredUid': widget.uid, 'status': 'PENDING', 'rewardStatus': 'PENDING', 'tapjoyTasksRequired': 3, 'rewardAmount': 20, 'appliedAt': DateTime.now().millisecondsSinceEpoch, 'source': 'EARN_PAGE'};
      final response = await http.put(Uri.parse('$dbUrl/users/${widget.uid}/referral.json?auth=${widget.token}'), body: jsonEncode(referral)).timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) throw Exception('Referral code save nahi hua (HTTP ${response.statusCode}).');
      if (!mounted) return;
      setState(() { _appliedCode = code; _referralStatus = 'PENDING'; _depositStatus = 'WAITING_FOR_3_TAPJOY_TASKS'; _rewardStatus = 'PENDING'; _referralInput.clear(); });
      info('Referral linked. 3 Tapjoy tasks complete karke Admin review request bhejein; approval par ₹20 milega.');
    } catch (error) { info(error.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _applyingReferral = false); }
  }

  Future<void> _requestReferralReview() async {
    if (widget.uid.isEmpty || widget.token.isEmpty || _appliedCode.isEmpty) return info('Referral record nahi mila.');
    if (_referralReviewStatus == 'PENDING' || _referralReviewStatus == 'APPROVED') return info('Referral review request pehle hi submit ho chuki hai.');
    final referralRes = await http.get(Uri.parse('$dbUrl/users/${widget.uid}/referral.json?auth=${widget.token}')).timeout(const Duration(seconds: 15));
    if (referralRes.statusCode != 200 || referralRes.body.trim() == 'null') return info('Referral record verify nahi hua.');
    final referral = jsonDecode(referralRes.body);
    if (referral is! Map) return info('Referral record invalid hai.');
    final referrerUid = (referral['referrerUid'] ?? '').toString();
    if (referrerUid.isEmpty || referrerUid == widget.uid) return info('Self-referral ya invalid owner detected.');
    setState(() => _requestingReferralReview = true);
    try {
      final url = Uri.parse('$dbUrl/referral_review_requests/${widget.uid}.json?auth=${widget.token}');
      final existing = await http.get(url).timeout(const Duration(seconds: 15));
      if (existing.statusCode != 200) throw Exception('Review status read failed.');
      if (existing.body.trim() != 'null') throw Exception('Review request pehle hi exist karti hai.');
      final request = {'referredUid': widget.uid, 'referrerUid': referrerUid, 'tasksCompletedClaimed': 3, 'verification': 'MANUAL_TAPJOY_DASHBOARD', 'status': 'PENDING', 'createdAt': DateTime.now().millisecondsSinceEpoch};
      final saved = await http.put(url, body: jsonEncode(request)).timeout(const Duration(seconds: 20));
      if (saved.statusCode < 200 || saved.statusCode >= 300) throw Exception('Review request save nahi hui (HTTP ${saved.statusCode}).');
      if (!mounted) return;
      setState(() => _referralReviewStatus = 'PENDING');
      info('3-task review request Admin ko bhej di. Verification ke baad ₹20 approve hoga.');
    } catch (error) { info(error.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _requestingReferralReview = false); }
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      info('Link open nahi hua. Dobara try karein.');
    }
  }

  Future<void> _submitRewardClaim({
    required String taskId,
    required String title,
    required int coins,
    required String type,
  }) async {
    if (widget.uid.isEmpty || widget.token.isEmpty) return info('Reward service available nahi hai.');
    final requestId = '${taskId}_$_dailyKey';
    final url = Uri.parse('$dbUrl/reward_requests/${widget.uid}/$requestId.json?auth=${widget.token}');
    try {
      final existing = await http.get(url).timeout(const Duration(seconds: 15));
      if (existing.statusCode != 200) throw Exception('Reward request verify nahi hui.');
      if (existing.body.trim() != 'null') {
        final data = jsonDecode(existing.body);
        final status = data is Map ? (data['status'] ?? 'PENDING').toString().toUpperCase() : 'PENDING';
        if (mounted) setState(() => _claimStatus[taskId] = status);
        return info('Is task ki request pehle hi submit ho chuki hai: $status');
      }
      final request = {
        'uid': widget.uid,
        'taskId': taskId,
        'title': title,
        'type': type,
        'coins': coins,
        'status': 'PENDING',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'dailyKey': _dailyKey,
        'verification': 'ADMIN_REVIEW',
      };
      final response = await http.put(url, body: jsonEncode(request)).timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Request save nahi hui (HTTP ${response.statusCode}).');
      }
      if (mounted) setState(() => _claimStatus[taskId] = 'PENDING');
      info('Reward request Admin review ke liye Pending mein chali gayi. Coins approval se pehle credit nahi honge.');
    } catch (error) {
      info(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  void _startTimedTask(String id, int duration) {
    if (_claimStatus[id] == 'PENDING' || _claimStatus[id] == 'APPROVED') return;
    if (_timers[id]?.isActive == true) return;
    setState(() => _seconds[id] = duration);
    _timers[id]?.cancel();
    _timers[id] = Timer.periodic(const Duration(seconds: 1), (timer) {
      final next = (_seconds[id] ?? 0) - 1;
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _seconds[id] = next);
      if (next <= 0) {
        timer.cancel();
        _timers.remove(id);
      }
    });
  }

  Widget _status(String status) {
    final value = status.toUpperCase();
    final color = value == 'APPROVED' || value == 'DELIVERED'
        ? green
        : value == 'REJECTED'
            ? Colors.redAccent
            : gold;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(.12),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: color.withOpacity(.4)),
      ),
      child: Text(value.replaceAll('_', ' '), style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w900)),
    );
  }

  void info(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: raised,
        elevation: 0,
        duration: const Duration(seconds: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: green.withOpacity(.65))),
        content: Text(message, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
      ));
  }

  Widget _panel({required Widget child, EdgeInsets padding = const EdgeInsets.all(14)}) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: border)),
    child: child,
  );

  Widget _heading(String title, String subtitle) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 17, 2, 9),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: .5)),
      const SizedBox(height: 3),
      Text(subtitle, style: const TextStyle(color: muted, fontSize: 10)),
    ]),
  );

  Widget _claimButton(String taskId, String title, int coins, String type) {
    final status = _claimStatus[taskId] ?? '';
    if (status.isNotEmpty) {
      return _status(status);
    }
    final remaining = _seconds[taskId] ?? 0;
    if (remaining > 0) {
      return OutlinedButton(onPressed: null, child: Text('${remaining}s', style: const TextStyle(fontSize: 10)));
    }
    return ElevatedButton(
      onPressed: () => _submitRewardClaim(taskId: taskId, title: title, coins: coins, type: type),
      style: ElevatedButton.styleFrom(backgroundColor: gold, foregroundColor: bg, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
      child: const Text('CLAIM REVIEW', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900)),
    );
  }

  Widget tasks() => ListView(
    physics: const BouncingScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(14, 2, 14, 22),
    children: [
      _heading('TAPJOY OFFERWALL', 'Partner offers require verified provider callbacks'),
      _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: const [
          Icon(Icons.local_offer_outlined, color: gold, size: 25),
          SizedBox(width: 10),
          Expanded(child: Text('Complete App Quests & Earn Coins', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900))),
          Text('PARTNER', style: TextStyle(color: gold, fontSize: 9, fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 8),
        const Text('Tapjoy SDK / server callback is not connected yet. No simulated installs or automatic coins are used. Offer rewards will activate only after genuine completion verification.', style: TextStyle(color: muted, fontSize: 10, height: 1.4)),
      ])),
      _heading('REFER & EARN SQUAD HUB', 'Friend registers with your code + completes 3 Tapjoy tasks = ₹20 cash reward'),
      _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.confirmation_number_outlined, color: gold, size: 27),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('YOUR REFERRAL CODE', style: TextStyle(color: muted, fontSize: 9, fontWeight: FontWeight.w800)),
            SizedBox(height: 4),
            Text(_myReferralCode, style: const TextStyle(color: gold, fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: .5)),
          ])),
          IconButton(onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _myReferralCode));
            if (mounted) info('Referral code copied.');
          }, icon: const Icon(Icons.copy, color: green)),
        ]),
        const SizedBox(height: 7),
        const Text('₹20 cash reward tab milega jab aapka referred friend aapke code se register karke 3 genuine Tapjoy offerwall tasks complete kare. Tapjoy callback abhi connect nahi hai, isliye Admin dashboard par manually verify karke approve karega. Approval se pehle cash credit nahi hota.', style: TextStyle(color: Colors.white, fontSize: 10, height: 1.45)),
        const SizedBox(height: 11),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: (_referralReviewStatus == 'APPROVED' ? green : gold).withOpacity(.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: (_referralReviewStatus == 'APPROVED' ? green : gold).withOpacity(.35)),
          ),
          child: Text(
            _referralReviewStatus == 'APPROVED'
                ? '3/3 Tasks Verified — ₹20 Reward Approved'
                : _referralReviewStatus == 'PENDING'
                    ? '3/3 Tasks Completed — Pending Admin Approval'
                    : 'Tapjoy progress: Not synced yet • Complete 3 genuine offers, then request Admin verification.',
            style: TextStyle(color: _referralReviewStatus == 'APPROVED' ? green : gold, fontSize: 11, fontWeight: FontWeight.w900),
          ),
        ),
        const SizedBox(height: 11),
        if (_loading)
          const LinearProgressIndicator(minHeight: 2, color: green, backgroundColor: raised)
        else if (_appliedCode.isEmpty) ...[
          TextField(
            controller: _referralInput,
            textCapitalization: TextCapitalization.characters,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 1),
            decoration: const InputDecoration(
              labelText: 'Enter referral code',
              filled: true,
              fillColor: bg,
              labelStyle: TextStyle(color: muted, fontSize: 11),
              enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: border)),
              focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: green)),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: ElevatedButton(
            onPressed: _applyingReferral ? null : _applyReferral,
            style: ElevatedButton.styleFrom(backgroundColor: green, foregroundColor: bg),
            child: _applyingReferral ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: bg)) : const Text('APPLY REFERRAL CODE'),
          )),
        ] else ...[
          Row(children: [
            const Icon(Icons.verified_rounded, color: green, size: 17),
            const SizedBox(width: 6),
            Expanded(child: Text('Code $_appliedCode applied', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800))),
            _status(_referralStatus),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _status(_referralStatus), _status(_rewardStatus), _status(_referralReviewStatus),
          ]),
          SizedBox(width: double.infinity, child: ElevatedButton(
            onPressed: _requestingReferralReview || _referralReviewStatus == 'PENDING' || _referralReviewStatus == 'APPROVED' ? null : _requestReferralReview,
            style: ElevatedButton.styleFrom(backgroundColor: gold, foregroundColor: bg),
            child: _requestingReferralReview ? const CircularProgressIndicator(strokeWidth: 2) : const Text('REQUEST 3-TASK ADMIN VERIFICATION'),
          )),
          Align(alignment: Alignment.centerRight, child: TextButton.icon(
            onPressed: _loadState,
            icon: const Icon(Icons.refresh, size: 14, color: green),
            label: const Text('REFRESH STATUS', style: TextStyle(color: green, fontSize: 9, fontWeight: FontWeight.w900)),
          )),
        ],
      ])),
      _heading('OFFICIAL CHANNEL TASKS', 'Open each channel, wait 30 seconds, then request Admin review'),
      ..._socialTasks.map((task) {
        final id = 'social_${task['id']}';
        final remaining = _seconds[id] ?? 0;
        final status = _claimStatus[id] ?? '';
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _panel(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9), child: Row(children: [
            Icon(task['id'] == 'telegram' ? Icons.send : task['id'] == 'youtube' ? Icons.play_circle_fill : Icons.camera_alt,
              color: task['id'] == 'telegram' ? blue : task['id'] == 'youtube' ? Colors.redAccent : Colors.pinkAccent),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(task['title']!, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11)),
              Text(task['subtitle']!, style: const TextStyle(color: muted, fontSize: 9)),
              const Text('+100 Coins • Manual approval', style: TextStyle(color: gold, fontSize: 9, fontWeight: FontWeight.w800)),
            ])),
            if (status.isNotEmpty) _status(status)
            else if (remaining > 0) OutlinedButton(onPressed: null, child: Text('${remaining}s'))
            else if (_seconds.containsKey(id)) _claimButton(id, task['title']!, 100, 'SOCIAL_TASK')
            else OutlinedButton(onPressed: () async {
              await _open(task['url']!);
              _startTimedTask(id, 30);
            }, child: const Text('OPEN')),
          ])),
        );
      }),
    ],
  );

  Widget watch() => ListView(
    physics: const BouncingScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(14, 2, 14, 22),
    children: [
      _heading('7-DAY DAILY STREAK', 'Daily check-in claims are sent to Admin for approval'),
      _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: const [
          Icon(Icons.local_fire_department, color: gold, size: 29),
          SizedBox(width: 9),
          Expanded(child: Text('DAILY STREAK REWARD', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13))),
          Text('+20 COINS', style: TextStyle(color: gold, fontSize: 10, fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 8),
        const Text('Claim requests are unique per day and stay pending until Admin verifies them. A local timer never credits coins.', style: TextStyle(color: muted, fontSize: 10, height: 1.4)),
        const SizedBox(height: 10),
        _claimButton('daily_streak', '7-Day Streak Check-In', 20, 'DAILY_STREAK'),
      ])),
      _heading('WATCH & EARN ADS', 'Rewarded ads require a verified ad network callback'),
      _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
        Row(children: [
          Icon(Icons.ondemand_video, color: gold, size: 28),
          SizedBox(width: 10),
          Expanded(child: Text('WATCH A REWARDED AD', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
          Text('+10 COINS', style: TextStyle(color: gold, fontWeight: FontWeight.w900, fontSize: 10)),
        ]),
        SizedBox(height: 8),
        Text('Daily limit: 20 ads • Reset: 5:00 AM • Cooldown: 5 seconds. Reward button stays unavailable until a real rewarded-ad provider is connected. Banner/popunder ads are not treated as rewarded ads.', style: TextStyle(color: muted, fontSize: 10, height: 1.45)),
      ])),
      _heading('DAILY BONUS CRATE', 'One pending claim per day'),
      _panel(child: Row(children: [
        const Icon(Icons.card_giftcard, color: green, size: 28),
        const SizedBox(width: 10),
        const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('DAILY BONUS CRATE', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
          SizedBox(height: 3),
          Text('+10 Coins • Admin approval required', style: TextStyle(color: muted, fontSize: 9)),
        ])),
        _claimButton('daily_crate', 'Daily Bonus Crate', 10, 'DAILY_CRATE'),
      ])),
    ],
  );

  Widget youtube() => ListView(
    physics: const BouncingScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(14, 2, 14, 22),
    children: [
      _heading('DAILY YOUTUBE VIDEO TASKS', 'Watch for 15 seconds, then submit a claim for review'),
      ..._videoTasks.map((task) {
        final id = 'video_${task['id']}';
        final remaining = _seconds[id] ?? 0;
        final status = _claimStatus[id] ?? '';
        return Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.play_circle_fill, color: Colors.redAccent, size: 27),
              const SizedBox(width: 9),
              Expanded(child: Text(task['title']!, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11))),
              const Text('+60', style: TextStyle(color: gold, fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 9),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () async {
                await _open(task['url']!);
                _startTimedTask(id, 15);
              }, child: const Text('WATCH VIDEO'))),
              const SizedBox(width: 8),
              if (status.isNotEmpty) _status(status)
              else if (remaining > 0) OutlinedButton(onPressed: null, child: Text('${remaining}s'))
              else if (_seconds.containsKey(id)) _claimButton(id, task['title']!, 60, 'YOUTUBE_TASK')
              else const Text('15s timer', style: TextStyle(color: muted, fontSize: 9)),
            ]),
          ])),
        );
      }),
      _panel(child: const Text('Coins are added only after Admin approval. Opening a video or waiting for a timer is not treated as proof of completion.', style: TextStyle(color: muted, fontSize: 10, height: 1.4))),
    ],
  );

  @override
  Widget build(BuildContext context) {
    const labels = ['Tasks', 'Watch & Earn', 'YouTube Video'];
    return Column(children: [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 13),
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF12352B), surface, Color(0xFF12101B)]),
          border: Border(bottom: BorderSide(color: border)),
        ),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('EARN CENTER', style: TextStyle(color: green, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 1)),
          SizedBox(height: 4),
          Text('Tasks • Daily rewards • Video challenges', style: TextStyle(color: muted, fontSize: 10)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 9, 8, 4),
        child: Row(children: List.generate(3, (i) => Expanded(child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: ChoiceChip(
            label: SizedBox(width: double.infinity, child: Text(labels[i], textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800))),
            selected: selected == i,
            onSelected: (_) => setState(() => selected = i),
            selectedColor: green.withOpacity(.22),
            backgroundColor: surface,
            showCheckmark: false,
          ),
        )))),
      ),
      Expanded(child: IndexedStack(index: selected, children: [tasks(), watch(), youtube()])),
    ]);
  }
}
