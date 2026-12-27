import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:unity_ads_plugin/unity_ads_plugin.dart';
import 'package:share_plus/share_plus.dart';


const String kApiKey = 'AIzaSyDdXPfU6_RkgFXyq58nUeEFIQI3JI_nVf0';
const String kDbUrl = 'https://sk-esports-live-default-rtdb.asia-southeast1.firebasedatabase.app';
const String kAdmin = 'sahidkhanmewati02@gmail.com';

void main() => runApp(MaterialApp(
      title: 'SK ESPORTS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF06090E),
        cardColor: const Color(0xFF0D141F),
      ),
      home: const AuthScreen(),
    ));

Uri? _resolveAdTarget(String raw) {
  final value = raw.trim();
  if (value.startsWith('intent://')) {
    final fallback = RegExp(r'S\.browser_fallback_url=([^;]+)').firstMatch(value);
    if (fallback != null) {
      final decoded = Uri.decodeComponent(fallback.group(1)!);
      final parsed = Uri.tryParse(decoded);
      if (parsed != null && (parsed.scheme == 'https' || parsed.scheme == 'http')) return parsed;
    }
    final hostPath = value.substring('intent://'.length).split('#Intent;').first;
    return Uri.tryParse('https://$hostPath');
  }
  if (value.startsWith('market://')) {
    final market = Uri.tryParse(value);
    final packageId = market?.queryParameters['id'];
    if (packageId != null && packageId.isNotEmpty) {
      return Uri.parse('https://play.google.com/store/apps/details?id=${Uri.encodeComponent(packageId)}');
    }
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) return uri;
  return null;
}

Future<void> _openAdTargetOnce(String raw) async {
  final uri = _resolveAdTarget(raw);
  if (uri == null) return;
  try {
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened) await launchUrl(uri, mode: LaunchMode.platformDefault);
  } catch (_) {
    try { await launchUrl(uri, mode: LaunchMode.platformDefault); } catch (_) {}
  }
}

class AdViewerDialog extends StatefulWidget {
  final String title, url;
  final int? seconds;
  final VoidCallback onContinue;
  final bool openExternalOnClose;
  const AdViewerDialog({super.key, required this.title, required this.url, required this.seconds, required this.onContinue, this.openExternalOnClose = false});
  @override
  State<AdViewerDialog> createState() => _AdViewerDialogState();
}

class _AdViewerDialogState extends State<AdViewerDialog> {
  late final WebViewController _controller;
  Timer? _timer;
  int _remaining = 0;
  bool _finished = false;
  String? _lastHttpUrl;
  String? _pendingExternalUrl;

  @override
  void initState() {
    super.initState();
    _remaining = widget.seconds ?? 0;
    _lastHttpUrl = widget.url;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('AdExternal', onMessageReceived: (message) {
        final target = _resolveAdTarget(message.message);
        if (target != null) _pendingExternalUrl = target.toString();
      })
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (url) async {
          try {
            await _controller.runJavaScript('''
              (function() {
                if (window.__skEspAdsHooked) return;
                window.__skEspAdsHooked = true;
                window.open = function(target) {
                  if (target) AdExternal.postMessage(String(target));
                  return null;
                };
                document.addEventListener('click', function(event) {
                  var anchor = event.target && event.target.closest ? event.target.closest('a') : null;
                  if (anchor && anchor.href && anchor.target === '_blank') {
                    event.preventDefault();
                    AdExternal.postMessage(anchor.href);
                  }
                }, true);
              })();
            ''');
          } catch (_) {}
        },
        onNavigationRequest: (request) {
          final raw = request.url;
          final uri = Uri.tryParse(raw);
          if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
            if (request.isMainFrame) _lastHttpUrl = raw;
            return NavigationDecision.navigate;
          }
          if (raw.startsWith('intent://') || raw.startsWith('market://')) {
            final target = _resolveAdTarget(raw);
            if (target != null) _pendingExternalUrl = target.toString();
            return NavigationDecision.prevent;
          }
          return NavigationDecision.prevent;
        },
      ))
      ..loadRequest(Uri.parse(widget.url));
    if (widget.seconds != null && widget.seconds! > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted || _finished) { timer.cancel(); return; }
        if (_remaining <= 1) {
          timer.cancel();
          setState(() => _remaining = 0);
        } else {
          setState(() => _remaining--);
        }
      });
    }
  }

  Future<void> _finishAd() async {
    if (_finished) return;
    _finished = true;
    _timer?.cancel();
    final destination = _pendingExternalUrl ?? _lastHttpUrl ?? widget.url;
    if (mounted) Navigator.of(context).pop();
    if (widget.openExternalOnClose) await _openAdTargetOnce(destination);
    widget.onContinue();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WillPopScope(
    onWillPop: () async {
      if (widget.seconds == null || _remaining == 0) {
        await _finishAd();
      }
      return false;
    },
    child: Dialog(
      insetPadding: EdgeInsets.zero,
      backgroundColor: const Color(0xFF06090E),
      child: SizedBox.expand(
        child: Column(children: [
          Container(
            color: const Color(0xFF0D141F),
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: SafeArea(
              bottom: false,
              child: Row(children: [
                Expanded(child: Text(
                  widget.seconds == null ? 'Sponsored Ad' : (_remaining > 0 ? 'Ad: Please wait ${_remaining}s...' : 'Ad: Ready to continue'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                )),
                ElevatedButton(
                  onPressed: (widget.seconds == null || _remaining == 0) ? _finishAd : null,
                  child: Text(widget.seconds == null ? 'Close / Skip' : 'Continue'),
                ),
              ]),
            ),
          ),
          Expanded(child: WebViewWidget(controller: _controller)),
        ]),
      ),
    ),
  );
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _name = TextEditingController(),
      _email = TextEditingController(),
      _pass = TextEditingController();
  bool _isLogin = true, _showPass = false, _loading = false, _checking = true;

  @override
  void initState() {
    super.initState();
    _autoLogin();
  }

  Future _autoLogin() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final rt = sp.getString('rt'), email = sp.getString('email');
      if (rt != null && email != null) {
        final res = await http.post(
          Uri.parse('https://securetoken.googleapis.com/v1/token?key=$kApiKey'),
          body: {'grant_type': 'refresh_token', 'refresh_token': rt},
        );
        final d = jsonDecode(res.body);
        if (res.statusCode == 200 && mounted) {
          await sp.setString('rt', d['refresh_token']);
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => HomeScreen(uid: d['user_id'], token: d['id_token'], email: email),
            ),
          );
          return;
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _checking = false);
  }

  void _msg(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  Future _forgotPass() async {
    final e = _email.text.trim();
    if (!e.contains('@')) return _msg('Pehle upar apna Email dalein!');
    try {
      final res = await http.post(
        Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$kApiKey'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'requestType': 'PASSWORD_RESET', 'email': e}),
      );
      final d = jsonDecode(res.body);
      if (res.statusCode != 200) throw Exception(d['error']?['message'] ?? 'Failed');
      _msg('Password reset link aapke Email par bhej diya gaya hai!');
    } catch (err) {
      _msg(err.toString().replaceAll('Exception: ', ''));
    }
  }

  Future<void> _sendVerificationEmail(String idToken) async {
    final res = await http.post(
      Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$kApiKey'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'requestType': 'VERIFY_EMAIL', 'idToken': idToken}),
    );
    final data = jsonDecode(res.body);
    if (res.statusCode != 200) {
      throw Exception(data['error']?['message'] ?? 'Verification email send nahi hua.');
    }
  }


  Future<void> _recoverMissingProfile({required String uid, required String token, required String email}) async {
    final profileUrl = Uri.parse('$kDbUrl/users/$uid.json?auth=$token');
    final existing = await http.get(profileUrl).timeout(const Duration(seconds: 20));
    if (existing.statusCode != 200) throw Exception('Profile check failed (HTTP ${existing.statusCode}). Firebase Rules check karein; existing data untouched hai.');
    if (existing.body.trim() != 'null') return;
    final recoveredName = email.split('@').first.trim();
    final profile = <String, dynamic>{'email': email, 'ign': recoveredName.isEmpty ? 'SK_Player' : recoveredName, 'bgmiId': 'Not Set', 'wallet': 0};
    final save = await http.put(profileUrl, body: jsonEncode(profile)).timeout(const Duration(seconds: 20));
    if (save.statusCode < 200 || save.statusCode >= 300) throw Exception('Auth account mil gaya, lekin missing profile create nahi hua (HTTP ${save.statusCode}). Existing profile overwrite nahi kiya.');
    final verify = await http.get(profileUrl).timeout(const Duration(seconds: 20));
    if (verify.statusCode != 200 || verify.body.trim() == 'null') throw Exception('Profile recovery verify nahi hui. Firebase data ko dobara check karein.');
  }

  Future _submit() async {
    final e = _email.text.trim(), p = _pass.text.trim();
    if (!e.contains('@') || !RegExp(r'^.{6,}$').hasMatch(p)) {
      return _msg('Sahi Email aur 6+ digit Password dalein!');
    }
    if (!_isLogin && _name.text.trim().isEmpty) {
      return _msg('Apna Naam dalein!');
    }
    setState(() => _loading = true);
    try {
      final ep = _isLogin ? 'accounts:signInWithPassword' : 'accounts:signUp';
      final res = await http.post(
        Uri.parse('https://identitytoolkit.googleapis.com/v1/$ep?key=$kApiKey'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': e, 'password': p, 'returnSecureToken': true}),
      );
      final data = jsonDecode(res.body);
      if (res.statusCode != 200) {
        final authCode = (data['error']?['message'] ?? 'AUTH_FAILED').toString();
        if (_isLogin && authCode == 'INVALID_LOGIN_CREDENTIALS') {
          throw Exception('Email ya password Firebase Authentication se match nahi hua. Forgot Password se isi Gmail par password reset karein; purane saved login par bharosa na karein.');
        }
        if (_isLogin && authCode == 'USER_DISABLED') {
          throw Exception('Ye Firebase account disabled hai. Firebase Authentication > Users mein account status check karein.');
        }
        throw Exception(authCode);
      }
      final String uid = data['localId'], token = data['idToken'];
      if (_isLogin) {
        // Login requires valid Email + Password only.
        // Keep profile recovery for Auth accounts whose RTDB profile is genuinely missing.
        await _recoverMissingProfile(uid: uid, token: token, email: e);
      }
      final sp = await SharedPreferences.getInstance();
      await sp.setString('rt', data['refreshToken']);
      await sp.setString('email', e);

      if (!_isLogin) {
        // Registration profile keeps the same Firebase UID. Require Gmail verification
        // before saving a persistent app session or entering the tournament app.
        await _sendVerificationEmail(token);
        await sp.remove('rt');
        await sp.remove('email');
        if (!mounted) return;
        setState(() => _isLogin = true);
        _msg('Registration ho gaya! Gmail inbox/Spam mein verification link bheja hai. Link verify karke isi Email aur Password se login karein.');
        return;
      }
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => HomeScreen(uid: uid, token: token, email: e),
        ),
      );
    } catch (err) {
      _msg(err.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: Color(0xFFF59E0B))));
    }
    return Scaffold(
      backgroundColor: const Color(0xFF0D0718),
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/sk_esports_logo.png',
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
            ),
            Container(color: Colors.black.withOpacity(0.16)),
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Card(
                  color: const Color(0xCC17121D),
                  elevation: 12,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_isLogin ? 'Player Login' : 'Create Account', style: const TextStyle(color: Colors.grey)),
                const SizedBox(height: 14),
                if (!_isLogin) ...[
                  TextField(controller: _name, decoration: const InputDecoration(labelText: 'Your Name', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                ],
                TextField(controller: _email, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(
                  controller: _pass,
                  obscureText: !_showPass,
                  decoration: InputDecoration(
                    labelText: 'Password (6+ chars)',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(_showPass ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _showPass = !_showPass),
                    ),
                  ),
                ),
                                if (_isLogin)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _forgotPass,
                      child: const Text('Forgot Password?', style: TextStyle(color: Color(0xFFF59E0B))),
                    ),
                  ),

                  const SizedBox(height: 14),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF59E0B),
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: _loading ? null : _submit,
                  child: _loading
                      ? const CircularProgressIndicator(color: Colors.black)
                      : Text(
                          _isLogin ? 'LOGIN' : 'SIGN UP',
                          style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                        ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => setState(() => _isLogin = !_isLogin),
                  child: Text(_isLogin ? 'New Player? Sign Up' : 'Already have account? Login'),
                ),
                    ]),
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

class AdsterraBanner extends StatefulWidget {
  final String code;
  const AdsterraBanner({super.key, required this.code});
  @override
  State<AdsterraBanner> createState() => _AdsterraBannerState();
}
class _AdsterraBannerState extends State<AdsterraBanner> {
  late final WebViewController _controller;
  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF121212))
      ..addJavaScriptChannel('ExternalLink', onMessageReceived: (message) async {
        final uri = Uri.tryParse(message.message);
        if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      })
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) async {
          final uri = Uri.tryParse(request.url);
          if (request.isMainFrame && uri != null &&
              (uri.scheme == 'https' || uri.scheme == 'http')) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ))
      ..loadHtmlString(_buildAdHtml(widget.code), baseUrl: 'https://skplaystudio.github.io');
  }
  String _buildAdHtml(String code) => '''
<!doctype html><html><head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0">
<style>
html,body{margin:0;padding:0;width:320px;height:50px;overflow:hidden;background:transparent}
#ad-slot{width:320px;height:50px;overflow:hidden;display:flex;align-items:center;justify-content:center}
</style></head><body style="margin:0;padding:0;background:transparent;display:flex;justify-content:center;align-items:center;">
<div id="ad-slot">$code</div>
<script>
(function(){
  window.open=function(url){if(url)ExternalLink.postMessage(String(url));return null;};
  document.addEventListener('click',function(event){
    var link=event.target&&event.target.closest?event.target.closest('a'):null;
    if(link&&link.href){event.preventDefault();ExternalLink.postMessage(link.href);}
  },true);
})();
</script></body></html>
''';
  @override
  Widget build(BuildContext context) => SizedBox(
    width:320,height:50,child:WebViewWidget(controller:_controller));
}

class HomeScreen extends StatefulWidget {
  final String uid, token, email;
  const HomeScreen({super.key, required this.uid, required this.token, required this.email});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool get isSuperAdmin => widget.email.toLowerCase() == kAdmin.toLowerCase();
  bool _isCoAdmin = false;
  bool get isAdmin => isSuperAdmin || _isCoAdmin;
  Map<String, dynamic> _adminPermissions = {};
  String _permissionLoadError = '';
  static const Map<String, String> _permissionLabels = {
    'matches_view': 'Matches • View players and match details',
    'matches_manage': 'Matches • Create, edit, delete, room and hold',
    'voting_view': 'Voting • View Admin Picks and voting results',
    'voting_manage': 'Voting • Configure voting admins for matches',
    'players_view': 'Players • View player list and profiles',
    'deposits_view': 'Deposits • View deposit requests',
    'withdrawals_view': 'Withdrawals • View withdrawal requests',
    'chat_moderate': 'Chat • Pin and delete messages',
  };
  bool _can(String key) => isSuperAdmin || (_isCoAdmin && _adminPermissions[key] == true);
  int _tab = 0, _wallet = 0, _coins = 0;
  int _earnTab = 0;
  Map<String,dynamic> _adsConfig = {};
  Map<String, dynamic> _adLimits = {'watchAndEarnDailyCap': 10, 'freeScrimAdsRequired': 3, 'taskClaimAdsUnlimited': true};
  int _watchAndEarnCompletedToday = 0;
  String _watchAndEarnDateKey = '';
  bool _watchProgressLoaded = false;
  int _watchStreamGeneration = 0;
  http.Client? _watchStreamClient;
  Timer? _watchReconnectTimer;
  final _watchCapController = TextEditingController(text: '10');
  final _freeScrimRequiredController = TextEditingController(text: '3');
  final _referralBonusController = TextEditingController(text: '250');
  int _referralBonusCoins = 250;
  List<Map<String, dynamic>> _referredPlayers = [];
  List<Map<String,dynamic>> _youtubeTasks = [];
  final Map<String, Map<String, TextEditingController>> _channelTaskControllers = {};
  final Map<String, bool> _channelTaskEnabled = {'telegram': true, 'youtube': true, 'instagram': true};
  Map<String, Map<String, dynamic>> _channelTasks = {};
  Map<String, Map<String, dynamic>> _customChannelTasks = {};
  Map<String, dynamic> _channelTaskClaims = {};
  bool _unityReady = false, _unityInitStarted = false, _unityLoading = false;
  String _unityStatus = 'Unity Ads configuration loading';
  String _matchFilter = 'All';
  final Set<String> _demoTasksCompleted = <String>{};
  String _ign = 'Player', _bgmiId = 'Not Set', _upiId = '', _qrUrl = '';
  String _realName = '', _gender = 'Prefer not to say', _payoutType = 'UPI', _payoutHolder = '', _payoutAccount = '', _payoutIfsc = '';
  String _joinAdUrl = 'https://example.com', _roomAdUrl = 'https://example.com';
  String _promoImageUrl = '', _promoClickUrl = '';
  List<Map<String,dynamic>> _promoSlides=[];
  bool _promoAutoSlide=true;
  String _adsterraBannerCode = '';
  bool _promoEnabled = false, _autoBannerAdEnabled = true, _bannerEnabled = false;
  bool _unityBannerEnabled=false;
  String _unityBannerPlacement='BP_Banner_Android';
  int _unityBannerRefresh=30;
  bool _loading = true;
  String _superAdminUid = '';
  DateTime _clock = DateTime.now();
  Timer? _matchTicker;
  Timer? _channelTaskConfigTicker;
  Timer? _rewardPollTimer;
  List _matches = [], _txns = [], _deps = [], _withs = [], _users = [], _chatMessages = [], _aboutLinks = [], _matchAccounts = [];
  String _rulesText = 'BGMI Level 30+ ID required.\nRoom ID & Password match se 15 minute pehle milega.\nChat mein abuse, spam aur personal details share na karein.\nEntry fee aur withdrawal ke liye sahi UTR/UPI details dein.';
  final _chatC = TextEditingController(), _aboutLinksC = TextEditingController(), _rulesC = TextEditingController();
  final _upiC = TextEditingController(), _qrC = TextEditingController();
  final _joinAdUrlController = TextEditingController(text: 'https://example.com');
  final _roomAdUrlController = TextEditingController(text: 'https://example.com');
  final _promoImageUrlController = TextEditingController();
  final _promoClickUrlController = TextEditingController();
  final _adsterraBannerCodeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _matchTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_watchAndEarnDateKey != _currentRewardDayKey()) _startWatchProgressStream();
      setState(() => _clock = DateTime.now());
    });
    _initChannelTaskControllers();
    _startWatchProgressStream();
    _sync();
    _channelTaskConfigTicker = Timer.periodic(const Duration(seconds: 25), (_) => _refreshOfficialTasks());
  }

  @override
  void dispose() {
    _matchTicker?.cancel();
    _watchStreamGeneration++;
    _watchReconnectTimer?.cancel();
    _watchStreamClient?.close();
    _channelTaskConfigTicker?.cancel();
    _rewardPollTimer?.cancel();
    _upiC.dispose(); _qrC.dispose(); _joinAdUrlController.dispose(); _roomAdUrlController.dispose(); _promoImageUrlController.dispose(); _promoClickUrlController.dispose(); _adsterraBannerCodeController.dispose();
    _watchCapController.dispose();
    _freeScrimRequiredController.dispose();
    _referralBonusController.dispose();
    for (final fields in _channelTaskControllers.values) {
      for (final controller in fields.values) { controller.dispose(); }
    }
    _chatC.dispose(); _aboutLinksC.dispose(); _rulesC.dispose();
    super.dispose();
  }

  void _msg(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  int _num(dynamic v) => int.tryParse('$v') ?? 0;

  int _matchStartTimestamp(Map m) {
    final direct = _num(m['startAt'] ?? m['startTime'] ?? m['scheduledAt']);
    if (direct > 0) return direct < 100000000000 ? direct * 1000 : direct;
    final raw = (m['startDateTime'] ?? m['scheduledDateTime'] ?? m['time'] ?? '').toString().trim();
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    return parsed?.millisecondsSinceEpoch ?? 0x7fffffffffffffff;
  }

  int _compareMatches(Map a, Map b) {
    final aDone = _isMatchCompleted(a), bDone = _isMatchCompleted(b);
    if (aDone != bDone) return aDone ? 1 : -1;
    final byStart = _matchStartTimestamp(a).compareTo(_matchStartTimestamp(b));
    if (byStart != 0) return byStart;
    return _num(b['createdAt']).compareTo(_num(a['createdAt']));
  }

  void _sortMatches() => _matches.sort((a, b) => _compareMatches(a as Map, b as Map));
  int _teamSize(Map m) {
    final mode = (m['mode'] ?? 'SOLO').toString().toUpperCase();
    if (mode.contains('SQUAD')) return 4;
    if (mode.contains('DUO')) return 2;
    return 1;
  }

  int _matchPlayerCount(Map m) {
    final players = m['players'];
    if (players is Map) return players.length;
    if (players is List) return players.length;
    return 0;
  }

  int _slotNumberFor(Map m, String uid) {
    final players = m['players'];
    if (players is Map) {
      final player = players[uid];
      if (player is Map) {
        final saved = _num(player['slotNumber']);
        if (saved > 0) return saved;
      }
      // Legacy roster entries may not have a persisted slotNumber.
      // Use their existing roster order for display without attempting a
      // Firebase write (which can fail under deployed RTDB rules).
      var position = 0;
      for (final key in players.keys) {
        position++;
        if (key.toString() == uid) return position;
      }
    } else if (players is List) {
      final index = players.indexWhere((entry) => entry is Map && (entry['uid'] ?? entry['userId'] ?? '').toString() == uid);
      if (index >= 0) return index + 1;
    }
    return 0;
  }

  int _nextSlotNumber(Map m) {
    final players = m['players'];
    var highest = players is Map ? players.length : (players is List ? players.length : 0);
    if (players is Map) {
      for (final value in players.values) {
        if (value is Map) highest = math.max(highest, _num(value['slotNumber']));
      }
    }
    return highest + 1;
  }

  int _rosterCollection(Map match, Map hisaab) {
    final fee = _num(match['fee']);
    final players = match['players'];
    var rosterTotal = 0;
    var rosterCount = 0;
    if (players is Map) {
      for (final p in players.values) {
        if (p is Map) {
          rosterCount++;
          rosterTotal += p['feePaid'] == null ? fee : _num(p['feePaid']);
        }
      }
    } else if (players is List) {
      for (final p in players) {
        if (p is Map) {
          rosterCount++;
          rosterTotal += p['feePaid'] == null ? fee : _num(p['feePaid']);
        }
      }
    }
    final joinedCount = _num(match['joined']);
    final missingRosterSlots = joinedCount > rosterCount ? joinedCount - rosterCount : 0;
    final calculated = rosterTotal + missingRosterSlots * fee;
    final saved = _num(hisaab['collection']);
    return calculated > saved ? calculated : saved;
  }

  Future<Map<String, dynamic>> _refreshMatchHisaabFromRoster(Map match) async {
    final id = match['id'].toString();
    final title = match['title']?.toString() ?? 'Match';
    final data = await _readMatchHisaab(id, title);
    final collection = _rosterCollection(match, data);
    if (collection != _num(data['collection'])) {
      final res = await http.patch(
        Uri.parse('$kDbUrl/match_hisaab/$id.json?auth=${widget.token}'),
        body: jsonEncode({'title': title, 'collection': collection, 'updatedAt': DateTime.now().millisecondsSinceEpoch}),
      );
      if (res.statusCode < 200 || res.statusCode >= 300) throw Exception('Roster se match collection update nahi hua.');
      data['collection'] = collection;
    }
    return data;
  }


  Future<void> _recoverMissingProfileInHome() async {
    final profileUrl = Uri.parse('$kDbUrl/users/${widget.uid}.json?auth=${widget.token}');
    final before = await http.get(profileUrl).timeout(const Duration(seconds: 20));
    if (before.statusCode != 200) throw Exception('Profile check failed HTTP ${before.statusCode}: ${before.body}');
    if (before.body.trim() != 'null') return;
    final recoveredName = widget.email.split('@').first.trim();
    final profile = <String, dynamic>{'email': widget.email, 'ign': recoveredName.isEmpty ? 'SK_Player' : recoveredName, 'bgmiId': 'Not Set', 'wallet': 0};
    final save = await http.put(profileUrl, body: jsonEncode(profile)).timeout(const Duration(seconds: 20));
    if (save.statusCode < 200 || save.statusCode >= 300) throw Exception('Missing profile create reject HTTP ${save.statusCode}: ${save.body}. Existing data overwrite nahi hua.');
    final verify = await http.get(profileUrl).timeout(const Duration(seconds: 20));
    if (verify.statusCode != 200 || verify.body.trim() == 'null') throw Exception('Profile recovery verify failed HTTP ${verify.statusCode}: ${verify.body}');
  }


  void _initializeUnityAds() {
    if (_unityInitStarted || _adsConfig['provider'] != 'unity' || _adsConfig['gameId']?.toString() != '800451347') return;
    if (_adsConfig['rewardedEnabled'] != true && _adsConfig['interstitialEnabled'] != true) return;
    _unityInitStarted = true;
    UnityAds.init(
      gameId: '800451347',
      // Production mode: Unity S2S callbacks require real ads, not test ads.
      testMode: false,
      onComplete: () { if (mounted) setState(() { _unityReady = true; _unityStatus = 'Unity Ads ready'; }); },
      onFailed: (error, message) { if (mounted) setState(() { _unityReady = false; _unityStatus = 'Unity Ads unavailable'; }); },
    );
  }

  void _initChannelTaskControllers() {
    const defaults = <String, Map<String, String>>{
      'telegram': {'title': 'Join Telegram Community', 'subtitle': 'SK ESPORTS Official', 'url': 'https://t.me/SK_ESPORTSOFFICIAL', 'coins': '15'},
      'youtube': {'title': 'Subscribe YouTube', 'subtitle': 'SK Sahid YT', 'url': 'https://youtube.com/@sk_sahidyt', 'coins': '15'},
      'instagram': {'title': 'Follow Instagram', 'subtitle': 'SK Play Studio', 'url': 'https://www.instagram.com/', 'coins': '15'},
    };
    for (final entry in defaults.entries) {
      _channelTaskControllers[entry.key] = {
        for (final field in entry.value.entries) field.key: TextEditingController(text: field.value),
      };
      _channelTasks[entry.key] = {
        'enabled': true, 'title': entry.value['title'], 'subtitle': entry.value['subtitle'],
        'url': entry.value['url'], 'coins': int.parse(entry.value['coins']!),
      };
    }
  }

  Future<void> _refreshOfficialTasks() async {
    if (!mounted) return;
    try {
      final token = await _freshAdminToken();
      final configResponse = await http.get(Uri.parse('$kDbUrl/config/channelTasks.json?auth=$token')).timeout(const Duration(seconds: 10));
      if (configResponse.statusCode == 200 && configResponse.body != 'null') {
        final raw = Map<String, dynamic>.from(jsonDecode(configResponse.body) as Map);
        if (mounted && !isAdmin) setState(() {
          for (final key in const ['telegram', 'youtube', 'instagram']) {
            final value = raw[key];
            if (value is Map) _channelTasks[key] = {...(_channelTasks[key] ?? <String, dynamic>{}), ...Map<String, dynamic>.from(value)};
          }
        });
      }
      final customResponse = await http.get(Uri.parse('$kDbUrl/config/customTasks.json?auth=$token')).timeout(const Duration(seconds: 10));
      if (customResponse.statusCode == 200) {
        final rawCustom = customResponse.body == 'null' ? <String,dynamic>{} : Map<String,dynamic>.from(jsonDecode(customResponse.body) as Map);
        if (mounted) setState(() => _customChannelTasks = {for (final entry in rawCustom.entries) if (entry.value is Map) entry.key: Map<String,dynamic>.from(entry.value as Map)});
      }
      if (!isAdmin) {
        final claimsResponse = await http.get(Uri.parse('$kDbUrl/userTaskClaims/${widget.uid}.json?auth=$token')).timeout(const Duration(seconds: 10));
        final tasksResponse = await http.get(Uri.parse('$kDbUrl/users/${widget.uid}/tasks.json?auth=$token')).timeout(const Duration(seconds: 10));
        if (claimsResponse.statusCode == 200) {
          final claims = claimsResponse.body == 'null' ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecode(claimsResponse.body) as Map);
          // Normalize legacy task IDs from the user's own claim ledger as well as
          // the mirrored users/{uid}/tasks ledger. This keeps completed tasks locked
          // even when an older client/Worker wrote telegram_join, youtube_subscribe,
          // or instagram_follow instead of the canonical key.
          for (final key in const ['telegram', 'telegram_join', 'youtube', 'youtube_subscribe', 'instagram', 'instagram_follow']) {
            final record = claims[key];
            if (record is Map) {
              final saved = Map<String, dynamic>.from(record);
              if ((saved['status'] ?? '').toString().toUpperCase() == 'CLAIMED' || saved['claimed'] == true) {
                final canonical = key.startsWith('telegram') ? 'telegram' : key.startsWith('youtube') ? 'youtube' : 'instagram';
                final existing = claims[canonical] is Map ? Map<String, dynamic>.from(claims[canonical]) : <String, dynamic>{};
                claims[canonical] = {...existing, ...saved, 'status': 'CLAIMED', 'claimed': true};
              }
            }
          }
          if (tasksResponse.statusCode == 200 && tasksResponse.body != 'null') {
            final tasks = Map<String, dynamic>.from(jsonDecode(tasksResponse.body) as Map);
            for (final key in const ['telegram', 'telegram_join', 'youtube', 'youtube_subscribe', 'instagram', 'instagram_follow']) {
              final mirror = tasks[key];
              if (mirror is Map) {
                final mirrored = Map<String, dynamic>.from(mirror);
                if ((mirrored['status'] ?? '').toString().toUpperCase() == 'CLAIMED' || mirrored['claimed'] == true) {
                  final canonical = key.startsWith('telegram') ? 'telegram' : key.startsWith('youtube') ? 'youtube' : 'instagram';
                  final existing = claims[canonical] is Map ? Map<String, dynamic>.from(claims[canonical]) : <String, dynamic>{};
                  claims[canonical] = {...existing, ...mirrored, 'status': 'CLAIMED', 'claimed': true};
                }
              }
            }
          }
          if (mounted) setState(() => _channelTaskClaims = claims);
        }
      }
    } catch (e) {
      // Keep the last confirmed state, but make authentication/rule failures visible.
      if (mounted && e.toString().contains('HTTP')) {
        _msg('Task status refresh failed. Internet/session ya Firebase Rules check karein.');
      }
    }
  }

  Future<void> _openOfficialChannelTask(String taskKey) async {
    if (mounted) ScaffoldMessenger.of(context).clearSnackBars();
    final task = _channelTasks[taskKey] ?? _customChannelTasks[taskKey];
    if (task == null || task['enabled'] != true) return _msg('This task is currently disabled.');
    final current = _channelTaskClaims[taskKey] is Map
        ? Map<String, dynamic>.from(_channelTaskClaims[taskKey]) : <String, dynamic>{};
    final status = (current['status'] ?? '').toString().toUpperCase();
    if (status == 'CLAIMED' || current['claimed'] == true) return _msg('This task is already claimed.');
    if (status == 'PENDING') {
      final pendingAt = _num(current['adCompletedAt']);
      final age = pendingAt > 0 ? DateTime.now().millisecondsSinceEpoch - pendingAt : 0;
      if (age < 30000) return _msg('Reward verification is still running. You can retry after 30 seconds.');
      final token = await _freshAdminToken();
      final retry = await http.patch(Uri.parse('$kDbUrl/userTaskClaims/${widget.uid}/$taskKey.json?auth=$token'), headers: {'Content-Type': 'application/json'}, body: jsonEncode({'status': 'JOINED', 'retryAvailableAt': DateTime.now().millisecondsSinceEpoch})).timeout(const Duration(seconds: 12));
      if (retry.statusCode < 200 || retry.statusCode >= 300) return _msg('Task retry state save nahi hui. Refresh karein.');
      if (mounted) setState(() => _channelTaskClaims[taskKey] = {...current, 'status': 'JOINED'});
      _showUnityRewarded(channelTaskKey: taskKey);
      return;
    }
    if (status == 'JOINED') {
      _showUnityRewarded(channelTaskKey: taskKey);
      return;
    }
    final uri = Uri.tryParse((task['url'] ?? '').toString().trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return _msg('Admin has not configured a valid HTTPS task link.');
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) return _msg('Channel link could not be opened. Please try again.');
      final record = <String, dynamic>{
        'status': 'JOINED', 'visitedAt': DateTime.now().millisecondsSinceEpoch,
        'taskTitle': (task['title'] ?? '').toString(),
      };
      final token = await _freshAdminToken();
      final res = await http.put(
        Uri.parse('$kDbUrl/userTaskClaims/${widget.uid}/$taskKey.json?auth=$token'),
        headers: {'Content-Type': 'application/json'}, body: jsonEncode(record),
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return _msg('Link opened, but task state could not be saved (HTTP ${res.statusCode}). Refresh and try again.');
      }
      // Confirm the canonical UID-scoped record is readable before showing JOINED.
      final verify = await http.get(
        Uri.parse('$kDbUrl/userTaskClaims/${widget.uid}/$taskKey.json?auth=$token'),
      ).timeout(const Duration(seconds: 10));
      if (verify.statusCode != 200 || verify.body.trim() == 'null') {
        return _msg('Task save verify nahi hua. Firebase Rules check karein; CLAIM abhi available nahi hai.');
      }
      final saved = Map<String, dynamic>.from(jsonDecode(verify.body) as Map);
      if ((saved['status'] ?? '').toString().toUpperCase() != 'JOINED') {
        return _msg('Task JOINED status database mein confirm nahi hua. Retry karein.');
      }
      if (mounted) setState(() => _channelTaskClaims[taskKey] = saved);
      _msg('Task JOINED status Firebase mein save ho gaya. Ab CLAIM kar sakte hain.');
    } catch (e) {
      _msg('Task link open nahi hua: $e');
    }
  }

  Future<void> _markChannelTaskPending(String taskKey) async {
    final current = _channelTaskClaims[taskKey] is Map
        ? Map<String, dynamic>.from(_channelTaskClaims[taskKey]) : <String, dynamic>{};
    if ((current['status'] ?? '').toString().toUpperCase() != 'JOINED') {
      return _msg('Task already submitted or claimed. Refresh to check its status.');
    }
    final claimId = '${widget.uid}_${taskKey}_${DateTime.now().microsecondsSinceEpoch}';
    final token = await _freshAdminToken();
    final res = await http.patch(
      Uri.parse('$kDbUrl/userTaskClaims/${widget.uid}/$taskKey.json?auth=$token'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'status': 'PENDING', 'claimId': claimId,
        'adCompletedAt': DateTime.now().millisecondsSinceEpoch,
        'rewardCoins': _num(_channelTasks[taskKey]?['coins']),
      }),
    ).timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return _msg('Ad complete hua, lekin verification request save nahi hui (HTTP ${res.statusCode}). Coins credit nahi hue; support se contact karein.');
    }
    if (mounted) setState(() => _channelTaskClaims[taskKey] = {...current, 'status': 'PENDING', 'claimId': claimId});
    _msg('Ad completed. Unity server verification pending hai; verified hone par coins credit honge.');
  }

  int _rewardProgressCount(dynamic value, String key) {
  if (value is num) return value.toInt();
  if (value is Map) {
    final count = value[key];
    if (count is num) return count.toInt();
    return int.tryParse((count ?? '0').toString()) ?? 0;
  }
  return int.tryParse((value ?? '0').toString()) ?? 0;
}

String _currentRewardDayKey() {
    final rewardDay = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)).subtract(const Duration(hours: 5));
    return '${rewardDay.year.toString().padLeft(4, '0')}${rewardDay.month.toString().padLeft(2, '0')}${rewardDay.day.toString().padLeft(2, '0')}';
  }

  // Firebase RTDB REST streaming is the onValue equivalent for this REST-only app.
  // Subscribe to exactly the same UID/day child that the Worker increments.
  void _startWatchProgressStream() {
    final dayKey = _currentRewardDayKey();
    final generation = ++_watchStreamGeneration;
    _watchReconnectTimer?.cancel();
    _watchStreamClient?.close();
    _watchStreamClient = null;
    if (_watchAndEarnDateKey != dayKey) {
      _watchAndEarnDateKey = dayKey;
      _watchProgressLoaded = false;
    }
    unawaited(_listenWatchProgress(dayKey, generation));
  }

  Future<void> _listenWatchProgress(String dayKey, int generation) async {
    final client = http.Client();
    _watchStreamClient = client;
    try {
      final token = await _freshAdminToken();
      if (!mounted || generation != _watchStreamGeneration) return;
      final request = http.Request('GET', Uri.parse(
        '$kDbUrl/watchAndEarnProgress/${widget.uid}/$dayKey.json?auth=$token',
      ));
      request.headers['Accept'] = 'text/event-stream';
      final response = await client.send(request).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) throw Exception('Watch progress HTTP ${response.statusCode}');
      String event = '';
      final data = <String>[];
      await for (final line in response.stream.transform(utf8.decoder).transform(const LineSplitter())) {
        if (!mounted || generation != _watchStreamGeneration) return;
        if (line.isEmpty) {
          if ((event == 'put' || event == 'patch') && data.isNotEmpty) {
            final payload = jsonDecode(data.join('\n'));
            if (payload is Map && payload['path'] == '/') {
              final count = _rewardProgressCount(payload['data'], dayKey);
              setState(() {
                _watchAndEarnCompletedToday = count;
                _watchProgressLoaded = true;
              });
            }
          }
          if (event == 'cancel' || event == 'auth_revoked') break;
          event = '';
          data.clear();
        } else if (line.startsWith('event:')) {
          event = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          data.add(line.substring(5).trimLeft());
        }
      }
    } catch (_) {
      // Keep the last confirmed count while reconnecting; never invent a zero.
    } finally {
      client.close();
      if (mounted && generation == _watchStreamGeneration) {
        if (identical(_watchStreamClient, client)) _watchStreamClient = null;
        _watchReconnectTimer = Timer(const Duration(seconds: 2), () {
          if (mounted && generation == _watchStreamGeneration) {
            unawaited(_listenWatchProgress(dayKey, generation));
          }
        });
      }
    }
  }

  Future<void> _refreshRewardState() async {
    try {
      Future<http.Response> readCoins(String token) => http.get(
        Uri.parse('$kDbUrl/users/${widget.uid}/coins.json?auth=$token'),
      ).timeout(const Duration(seconds: 12));
      var response = await readCoins(widget.token);
      if (response.statusCode == 401) response = await readCoins(await _freshAdminToken());
      if (response.statusCode != 200 || !mounted) return;
      final coins = response.body.trim() == 'null' ? 0 : _num(jsonDecode(response.body));
      if (_coins != coins) setState(() => _coins = coins);
    } catch (_) {
      // Keep the last confirmed coin balance during a temporary network failure.
    }
  }

  Future<bool> _rewardCredited(String intentId, String? task, int coinsBefore, int adsBefore, bool watch) async {
    try {
      final token = await _freshAdminToken();
      final res = await http.get(Uri.parse('$kDbUrl/activeRewardAdIntents/${widget.uid}/$intentId.json?auth=$token'));
      if (res.statusCode != 200 || res.body == 'null') return false;
      final intent = jsonDecode(res.body);
      if (intent['status'] == 'VERIFIED') return true;
      final hash = (intent['oidHash'] ?? intent['processingOidHash'] ?? '').toString();
      if (hash.isNotEmpty) {
        final r = await http.get(Uri.parse('$kDbUrl/unityCallbackReceipts/${widget.uid}/$hash.json?auth=$token'));
        if (r.statusCode == 200 && r.body != 'null') {
          final receipt = jsonDecode(r.body);
          if (receipt['status'] == 'COMPLETED' || receipt['status'] == 'CREDITED') return true;
        }
      }
      if (task != null) {
        await _refreshOfficialTasks();
        final state = _channelTaskClaims[task];
        if (state is Map && (state['claimed'] == true || state['status'] == 'CLAIMED')) return true;
      }
      if (watch && _activeRewardPolls == 1) {
        final c = await http.get(Uri.parse('$kDbUrl/users/${widget.uid}/coins.json?auth=$token'));
        final d = await http.get(Uri.parse('$kDbUrl/watchAndEarnProgress/${widget.uid}/${_currentRewardDayKey()}.json?auth=$token'));
        if (c.statusCode == 200 && d.statusCode == 200 && _num(jsonDecode(c.body)) > coinsBefore && _rewardProgressCount(jsonDecode(d.body), _currentRewardDayKey()) > adsBefore) return true;
      }
    } catch (_) {}
    return false;
  }

  int _activeRewardPolls = 0;
  Future<void> _startRewardStatePolling({required String intentId, String? channelTaskKey, required int coinsBefore, required int adsBefore, required bool watch}) async {
    _activeRewardPolls++;
    try {
    _rewardPollTimer?.cancel();
    for (var attempt = 0; attempt < 15 && mounted; attempt++) {
      await _refreshRewardState();
      try {
        final token = await _freshAdminToken();
        final uri = Uri.parse('$kDbUrl/activeRewardAdIntents/${widget.uid}/$intentId.json?auth=$token');
        final response = await http.get(uri).timeout(const Duration(seconds: 10));
        if (response.statusCode != 200) {
          if (attempt == 14 && mounted) _msg(await _rewardCredited(intentId, channelTaskKey, coinsBefore, adsBefore, watch) ? 'Reward credited successfully!' : 'Reward status check failed (HTTP ${response.statusCode}). Coins tab refresh karein; claim retry available hai.');
        } else if (response.body.trim() == 'null') {
          if (attempt == 14 && mounted) _msg(await _rewardCredited(intentId, channelTaskKey, coinsBefore, adsBefore, watch) ? 'Reward credited successfully!' : 'Reward intent Firebase mein nahi mila. Unity callback record nahi hua; CLAIM dobara try karein.');
        } else {
          final intent = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
          final status = (intent['status'] ?? '').toString().toUpperCase();
          if (status == 'VERIFIED') {
            if (channelTaskKey != null) await _refreshOfficialTasks();
            await _refreshRewardState();
            if (mounted) _msg('Reward verified! Coins and task status updated.');
            return;
          }
          if (status == 'FAILED' || status == 'CANCELLED') {
            if (channelTaskKey != null) await _refreshOfficialTasks();
            final reason = (intent['failureReason'] ?? intent['recoveryReason'] ?? 'Unity callback failed without a detailed reason').toString();
            if (mounted) _msg(await _rewardCredited(intentId, channelTaskKey, coinsBefore, adsBefore, watch) ? 'Reward credited successfully!' : 'Reward verification failed: $reason. CLAIM unlocked; please retry.');
            return;
          }
          if (status == 'PENDING' && attempt == 14) {
            if (channelTaskKey != null) await _refreshOfficialTasks();
            if (mounted) _msg(await _rewardCredited(intentId, channelTaskKey, coinsBefore, adsBefore, watch) ? 'Reward credited successfully!' : 'Unity S2S callback 30-second wait ke baad bhi nahi aaya. Coins credit nahi hue; CLAIM dobara try karein.');
            return;
          }
        }
      } catch (e) {
        if (attempt == 14 && mounted) _msg(await _rewardCredited(intentId, channelTaskKey, coinsBefore, adsBefore, watch) ? 'Reward credited successfully!' : 'Reward status read failed: $e. CLAIM dobara try karein.');
      }
      await Future.delayed(const Duration(seconds: 2));
    }
    } finally { _activeRewardPolls--; }
  }

  Future<void> _recordFreeScrimAd(Map match) async {
    final matchId = (match['id'] ?? '').toString();
    if (matchId.isEmpty) return _msg('Scrim ID missing.');
    if (match['players'] is Map && (match['players'] as Map).containsKey(widget.uid)) return _msg('Aap is scrim mein pehle se joined hain.');
    final required = _num(match['requiredAds'] ?? _adLimits['freeScrimAdsRequired']).toInt().clamp(0, 20);
    if (required == 0) return _join(match);
    try {
      final uri = Uri.parse('$kDbUrl/scrimAdProgress/${widget.uid}.json?auth=${widget.token}');
      final read = await http.get(uri).timeout(const Duration(seconds: 12));
      if (read.statusCode != 200) throw Exception('Scrim progress read failed HTTP ${read.statusCode}');
      final current = _rewardProgressCount(read.body == 'null' ? null : jsonDecode(read.body), matchId);
      if (current >= required) return _join(match);
      final next = current + 1;
      final write = await http.put(uri, body: jsonEncode(next)).timeout(const Duration(seconds: 12));
      if (write.statusCode < 200 || write.statusCode >= 300) throw Exception('Scrim progress save failed HTTP ${write.statusCode}');
      if (mounted) setState(() {});
      if (next >= required) { _msg('Free Scrim: $next/$required ads completed. Join form opening...'); await _join(match); }
      else { _msg('Free Scrim progress: $next/$required ads completed. Watch ${required - next} more.'); }
    } catch (e) { _msg('Scrim ad progress save nahi hua: $e'); }
  }

  Future<String?> _prepareUnityRewardIntent({String? channelTaskKey, Map? freeScrimMatch, bool watchAndEarn = false}) async {
    final type = watchAndEarn ? 'watch_and_earn' : (freeScrimMatch != null ? 'free_scrim' : 'channel_task');
    if (type == 'channel_task') {
      final key = channelTaskKey ?? '';
      final normalizedKey = key.toLowerCase();
      final disabled = normalizedKey.contains('youtube') ? _adLimits['youtubeTaskAdsEnabled'] == false : normalizedKey.contains('telegram') ? _adLimits['telegramTaskAdsEnabled'] == false : _adLimits['otherTaskAdsEnabled'] == false;
      if (disabled) { _msg('This task rewarded ad is currently disabled by Admin.'); return null; }
    }
    final reference = watchAndEarn ? _currentRewardDayKey() : (freeScrimMatch != null ? (freeScrimMatch['id'] ?? '').toString() : (channelTaskKey ?? ''));
    if (reference.isEmpty) { _msg('Reward task reference missing.'); return null; }
    try {
      final freshToken = await _freshAdminToken();
      final intentId = '${DateTime.now().microsecondsSinceEpoch}${math.Random.secure().nextInt(100000000).toString().padLeft(8, '0')}';
      final uri = Uri.parse('$kDbUrl/activeRewardAdIntents/${widget.uid}/$intentId.json?auth=$freshToken');
      final record = <String, dynamic>{
        'intentId': intentId,
        'type': type,
        'reference': reference,
        if (type == 'channel_task') 'rewardCoins': _num((_channelTasks[channelTaskKey] ?? _customChannelTasks[channelTaskKey])?['coins']).toInt(),
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        'status': 'PENDING',
      };
      final write = await http.put(uri, headers: {'Content-Type': 'application/json'}, body: jsonEncode(record)).timeout(const Duration(seconds: 12));
      if (write.statusCode < 200 || write.statusCode >= 300) throw Exception('Intent save failed HTTP ${write.statusCode}: ${write.body}');
      final verify = await http.get(uri).timeout(const Duration(seconds: 10));
      if (verify.statusCode != 200 || verify.body.trim() == 'null') throw Exception('Intent readback failed HTTP ${verify.statusCode}');
      final saved = Map<String, dynamic>.from(jsonDecode(verify.body) as Map);
      if (saved['intentId'] != intentId || saved['reference'] != reference || saved['status'] != 'PENDING') throw Exception('Intent readback mismatch');
      return intentId;
    } catch (e) {
      _msg('Reward verification request start nahi hui: $e');
      return null;
    }
  }

  Future<void> _cancelUnityRewardIntent(String intentId) async {
    try {
      final freshToken = await _freshAdminToken();
      final uri = Uri.parse('$kDbUrl/activeRewardAdIntents/${widget.uid}/$intentId.json?auth=$freshToken');
      final read = await http.get(uri).timeout(const Duration(seconds: 10));
      if (read.statusCode != 200 || read.body == 'null') return;
      final current = jsonDecode(read.body);
      // Do not cancel an intent once the server has started processing it.
      if (current is! Map || (current['status'] ?? '').toString().toUpperCase() != 'PENDING' ||
          (current['processingOidHash'] ?? '').toString().isNotEmpty) return;
      await http.patch(uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'status': 'CANCELLED'}),
      ).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  Future<void> _showUnityRewarded({String? channelTaskKey, Map? freeScrimMatch, bool watchAndEarn = false}) async {
    if (mounted) ScaffoldMessenger.of(context).clearSnackBars();
    final placement = (_adsConfig['rewardedPlacementId'] ?? '').toString().trim();
    if (_adsConfig['rewardedEnabled'] != true || placement.isEmpty) return _msg('Rewarded Ads disabled or Placement ID missing.');
    if (!_unityReady) return _msg(_unityStatus);
    if (watchAndEarn) {
      if (_adLimits['watchAndEarnEnabled'] == false) return _msg('Watch & Earn is currently disabled by Admin.');
      final cap = _num(_adLimits['watchAndEarnDailyCap']).toInt().clamp(1, 1000);
      final dayKey = _currentRewardDayKey();
      if (dayKey != _watchAndEarnDateKey) { _watchAndEarnDateKey = dayKey; _watchAndEarnCompletedToday = 0; }
      if (_adLimits['watchAndEarnMode'] != 'unlimited' && _watchAndEarnCompletedToday >= cap) return _msg('Daily Watch & Earn limit $cap/$cap reached. Reset 5:00 AM IST.');
    }
    if (freeScrimMatch != null) {
      if (_adLimits['freeScrimEnabled'] == false) return _msg('Free Scrim ads are currently disabled by Admin.');
      if (freeScrimMatch['players'] is Map && (freeScrimMatch['players'] as Map).containsKey(widget.uid)) return _msg('Aap is scrim mein pehle se joined hain.');
      final progressUri = Uri.parse('$kDbUrl/scrimAdProgress/${widget.uid}.json?auth=${widget.token}');
      final progressRes = await http.get(progressUri).timeout(const Duration(seconds: 12));
      if (progressRes.statusCode != 200) return _msg('Scrim ad progress load nahi hua. Retry karein.');
      final progressRaw = progressRes.body == 'null' ? null : jsonDecode(progressRes.body);
      final progress = _rewardProgressCount(progressRaw, (freeScrimMatch['id'] ?? '').toString());
      final required = _num(freeScrimMatch['requiredAds'] ?? _adLimits['freeScrimAdsRequired']).toInt().clamp(0, 20);
      if (required == 0 || progress >= required) return _join(freeScrimMatch);
    }
    final coinsBefore = _coins;
    final adsBefore = _watchAndEarnCompletedToday;
    final intentId = await _prepareUnityRewardIntent(channelTaskKey: channelTaskKey, freeScrimMatch: freeScrimMatch, watchAndEarn: watchAndEarn);
    if (intentId == null || !mounted) return;
    final encodedUid = base64Url.encode(utf8.encode(widget.uid)).replaceAll('=', '');
    final callbackServerId = 'r${encodedUid}_$intentId';
    setState(() { _unityLoading = true; _unityStatus = 'Loading rewarded ad...'; });
    UnityAds.load(
      placementId: placement,
      onComplete: (loaded) {
        if (!mounted) return;
        UnityAds.showVideoAd(
          placementId: loaded,
          serverId: callbackServerId,
          onSkipped: (_) {
            _cancelUnityRewardIntent(intentId);
            if (mounted) { setState(() { _unityLoading = false; _unityStatus = 'Ad skipped • no reward'; }); _msg('Ad skipped. No reward; try again.'); }
          },
          onComplete: (_) {
            if (mounted) {
              setState(() { _unityLoading = false; _unityStatus = 'Ad completed • waiting for Unity server verification'; });
              unawaited(_startRewardStatePolling(intentId: intentId, channelTaskKey: channelTaskKey, coinsBefore: coinsBefore, adsBefore: adsBefore, watch: watchAndEarn));
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(const SnackBar(
                  content: Text('Ad completed! Verifying reward...'),
                  duration: Duration(seconds: 2),
                ));
            }
          },
          onFailed: (_, error, message) {
            _cancelUnityRewardIntent(intentId);
            if (mounted) { setState(() { _unityLoading = false; _unityStatus = 'Ad failed'; }); _msg('Ad failed. No reward; you can retry.'); }
          },
        );
      },
      onFailed: (_, error, message) {
        _cancelUnityRewardIntent(intentId);
        if (mounted) { setState(() { _unityLoading = false; _unityStatus = 'Ad load failed'; }); _msg('Ad load failed. No reward; retry karein.'); }
      },
    );
  }

  Future _sync() async {
    setState(() => _loading = true);
    // Firebase ID tokens expire; refresh before protected REST reads.
    String sessionToken;
    try {
      sessionToken = await _freshAdminToken();
    } catch (e) {
      sessionToken = widget.token;
      _permissionLoadError = 'Session refresh failed: $e';
    }
    try {
      final cRes = await http.get(Uri.parse('$kDbUrl/config.json?auth=${sessionToken}'));
      if (cRes.statusCode == 200 && cRes.body != 'null') {
        final c = jsonDecode(cRes.body);
        _upiId = c['upiId'] ?? 'skesports@upi';
        _qrUrl = c['qrUrl'] ?? '';
        _joinAdUrl = c['joinAdUrl'] ?? 'https://example.com';
        _roomAdUrl = c['roomAdUrl'] ?? 'https://example.com';
        _promoImageUrl = c['promoImageUrl'] ?? '';
        final slides=c['promoSlides'];
        _promoSlides=slides is Map?slides.entries.map((e)=>{'id':e.key.toString(),...Map<String,dynamic>.from(e.value as Map)}).where((e)=>e['enabled']==true).toList():[];
        _promoAutoSlide=c['promoAutoSlideEnabled']!=false;
        _promoClickUrl = c['promoClickUrl'] ?? '';
        _promoEnabled = c['promoEnabled'] == true;
        _adsterraBannerCode = c['adsterraBannerCode']?.toString() ?? '';
        _autoBannerAdEnabled = c['autoBannerAdEnabled'] != false;
        _bannerEnabled = c['bannerEnabled'] == true;
        final unityAds=c['ads'] is Map?c['ads'] as Map:const {};
        _unityBannerEnabled=unityAds['bannerEnabled']==true;
        _unityBannerPlacement='${unityAds['bannerPlacementId']??'BP_Banner_Android'}';
        _unityBannerRefresh=(int.tryParse('${unityAds['bannerRefreshSeconds']??30}')??30).clamp(1,3600);
        _adsterraBannerCodeController.text = _adsterraBannerCode;
        _superAdminUid = '${c['superAdminUid'] ?? ''}';
        _joinAdUrlController.text = _joinAdUrl;
        _roomAdUrlController.text = _roomAdUrl;
        _promoImageUrlController.text = _promoImageUrl;
        _promoClickUrlController.text = _promoClickUrl;
      }
      if (isSuperAdmin) {
        _superAdminUid = widget.uid;
        await http.patch(Uri.parse('$kDbUrl/config.json?auth=${sessionToken}'), body: jsonEncode({'superAdminUid': widget.uid}));
      }
      _upiC.text = _upiId;
      _qrC.text = _qrUrl;

      final uRes = await http.get(Uri.parse('$kDbUrl/users/${widget.uid}.json?auth=${sessionToken}'));
      if (uRes.statusCode != 200) throw Exception('Profile read failed (${uRes.statusCode}); UID/session ya Rules mismatch ho sakta hai. Data overwrite nahi kiya.');
      var profileBody = uRes.body;
      if (profileBody.trim() == 'null') {
        await _recoverMissingProfileInHome();
        final recovered = await http.get(Uri.parse('$kDbUrl/users/${widget.uid}.json?auth=${sessionToken}'));
        if (recovered.statusCode != 200 || recovered.body.trim() == 'null') {
          throw Exception('Is UID ka profile abhi bhi nahi mila. Recovery result: HTTP ${recovered.statusCode} ${recovered.body}');
        }
        profileBody = recovered.body;
      }
      {
        final d = jsonDecode(profileBody);
        _ign = d['ign'] ?? 'SK_Player';
        _bgmiId = d['bgmiId'] ?? 'Not Set';
        _realName = d['realName'] ?? ''; _gender = d['gender'] ?? 'Prefer not to say';
        _upiId = d['upiId'] ?? ''; _payoutType = d['payoutType'] ?? 'UPI';
        _payoutHolder = d['payoutHolder'] ?? ''; _payoutAccount = d['payoutAccount'] ?? ''; _payoutIfsc = d['payoutIfsc'] ?? '';
        _wallet = _num(d['wallet']);
        _coins = _num(d['coins']);
        _isCoAdmin = !isSuperAdmin && d['role'] == 'coadmin';
        if (_isCoAdmin) {
          _permissionLoadError = '';
          _adminPermissions = {};
          final permissionUri = Uri.parse('$kDbUrl/adminPermissions/${Uri.encodeComponent(widget.uid)}.json')
              .replace(queryParameters: {'auth': sessionToken});
          var permissionRes = await http.get(permissionUri).timeout(const Duration(seconds: 15));
          // Retry once with a newly refreshed Firebase ID token if the first request is unauthorized.
          if (permissionRes.statusCode == 401) {
            final retryToken = await _freshAdminToken();
            permissionRes = await http.get(
              Uri.parse('$kDbUrl/adminPermissions/${Uri.encodeComponent(widget.uid)}.json')
                  .replace(queryParameters: {'auth': retryToken}),
            ).timeout(const Duration(seconds: 15));
          }
          if (permissionRes.statusCode == 200) {
            _adminPermissions = permissionRes.body.trim() == 'null'
                ? <String, dynamic>{}
                : Map<String, dynamic>.from(jsonDecode(permissionRes.body) as Map);
          } else {
            _permissionLoadError = 'Permission read failed (HTTP ${permissionRes.statusCode}): ${permissionRes.body}';
          }
        } else {
          _adminPermissions = {};
          _permissionLoadError = '';
        }
        if (d['txns'] is Map) {
          _txns = (d['txns'] as Map).entries
              .where((entry) => entry.value is Map)
              .map((entry) => <String, dynamic>{'id': entry.key.toString(), ...Map<String, dynamic>.from(entry.value as Map)})
              .toList()
            ..sort((a, b) => _historyTimestamp(b).compareTo(_historyTimestamp(a)));
        } else {
          _txns = [];
        }
      }

      final mRes = await http.get(Uri.parse('$kDbUrl/matches.json?auth=${sessionToken}'));
      if (mRes.statusCode != 200) throw Exception('Matches read failed (${mRes.statusCode}); matches ko write/reset nahi kiya gaya.');
      if (mRes.body != 'null') {
        final list = [];
        (jsonDecode(mRes.body) as Map).forEach((k, v) {
          if (v is Map) {
            list.add({
              ...v,
              'id': k,
              'isJoined': v['players'] is Map && (v['players'] as Map).containsKey(widget.uid),
            });
          }
        });
        _matches = list;
        // Legacy slots are derived from roster order for display. Do not
        // write them during screen refresh: deployed RTDB rules may reject
        // these migration writes and block the admin workflow.
        _sortMatches();
      } else {
        // Empty is displayed as empty. Never seed/overwrite the matches node here.
        _matches = [];
      }

      if (isSuperAdmin) {
        final hRes = await http.get(Uri.parse('$kDbUrl/match_hisaab.json?auth=${sessionToken}'));
        final raw = hRes.statusCode == 200 && hRes.body != 'null' ? jsonDecode(hRes.body) as Map : <String, dynamic>{};
        final accounts = <Map>[];
        for (final match in _matches) {
          final id = match['id'].toString();
          final saved = raw[id] is Map ? Map<String, dynamic>.from(raw[id]) : <String, dynamic>{};
          if (saved.isEmpty) {
            final fresh = {'title': match['title'] ?? 'Match', 'collection': 0, 'prizeSent': 0, 'settled': false, 'status': 'OPEN', 'updatedAt': DateTime.now().millisecondsSinceEpoch};
            await http.put(Uri.parse('$kDbUrl/match_hisaab/$id.json?auth=${sessionToken}'), body: jsonEncode(fresh));
            accounts.add({'id': id, ...fresh});
          } else {
            accounts.add({'id': id, ...saved, 'title': saved['title'] ?? match['title'] ?? 'Match'});
          }
        }
        // Keep settled records visible even if a match is no longer in the active matches list.
        raw.forEach((id, value) {
          if (value is Map && !accounts.any((a) => a['id'].toString() == id.toString())) accounts.add({'id': id.toString(), ...value});
        });
        accounts.sort((a,b) => (a['settled'] == true ? 1 : 0).compareTo(b['settled'] == true ? 1 : 0));
        _matchAccounts = accounts;
      } else {
        _matchAccounts = [];
      }

      if (isAdmin) {
        final chatRes = await http.get(Uri.parse('$kDbUrl/chat.json?auth=${sessionToken}'));
        if (chatRes.statusCode != 200) throw Exception('Chat read failed (${chatRes.statusCode}); chat ko empty nahi maana gaya.');
        final chats = <Map>[];
        if (chatRes.statusCode == 200 && chatRes.body != 'null') (jsonDecode(chatRes.body) as Map).forEach((k, v) { if (v is Map) chats.add({...v, 'id': k}); });
        _chatMessages = chats;
        // Co-Admins can read these queues only when Super Admin grants view access.
        if (isSuperAdmin || _can('deposits_view')) {
          final dRes = await http.get(Uri.parse('$kDbUrl/deposits.json?auth=${sessionToken}'));
          if (dRes.statusCode != 200) throw Exception('Deposits read failed (${dRes.statusCode}); records ko empty nahi maana gaya.');
          final deps = [];
          if (dRes.body != 'null') {
            (jsonDecode(dRes.body) as Map).forEach((k, v) { if (v is Map && v['status'] == 'PENDING') deps.add({...v, 'id': k}); });
          }
          _deps = deps.reversed.toList();
        } else { _deps = []; }
        if (isSuperAdmin || _can('withdrawals_view')) {
          final wRes = await http.get(Uri.parse('$kDbUrl/withdrawals.json?auth=${sessionToken}'));
          if (wRes.statusCode != 200) throw Exception('Withdrawals read failed (${wRes.statusCode}); records ko empty nahi maana gaya.');
          final withs = [];
          if (wRes.body != 'null') {
            (jsonDecode(wRes.body) as Map).forEach((k, v) { if (v is Map && (v['status'] ?? 'PENDING') == 'PENDING') withs.add({...v, 'id': k}); });
          }
          _withs = withs.reversed.toList();
        } else { _withs = []; }

        if (isSuperAdmin || _can('players_view')) {
          final allRes = await http.get(Uri.parse('$kDbUrl/users.json?auth=${sessionToken}'));
          if (allRes.statusCode != 200) throw Exception('All players read failed (${allRes.statusCode}); players ko empty nahi maana gaya.');
          final usrs = [];
          if (allRes.body != 'null') (jsonDecode(allRes.body) as Map).forEach((k, v) { if (v is Map) usrs.add({...v, 'uid': k}); });
          _users = usrs;
        } else { _users = []; }
        if (isSuperAdmin) await _refreshAdminDirectory();
      } else {
        final chatRes = await http.get(Uri.parse('$kDbUrl/chat.json?auth=${sessionToken}'));
        final chats = <Map>[];
        if (chatRes.statusCode == 200 && chatRes.body != 'null') (jsonDecode(chatRes.body) as Map).forEach((k, v) { if (v is Map) chats.add({...v, 'id': k}); });
        _chatMessages = chats;
      }
      final cfgRes = await http.get(Uri.parse('$kDbUrl/config.json?auth=${sessionToken}'));
      if (cfgRes.statusCode == 200 && cfgRes.body != 'null') {
        final cfg = jsonDecode(cfgRes.body);
        _adsConfig = cfg['ads'] is Map ? Map<String,dynamic>.from(cfg['ads']) : <String,dynamic>{};
        _adLimits = cfg['adLimits'] is Map
            ? <String, dynamic>{'watchAndEarnDailyCap': 10, 'freeScrimAdsRequired': 3, 'taskClaimAdsUnlimited': true, ...Map<String, dynamic>.from(cfg['adLimits'])}
            : <String, dynamic>{'watchAndEarnDailyCap': 10, 'freeScrimAdsRequired': 3, 'taskClaimAdsUnlimited': true};
        _watchCapController.text = _num(_adLimits['watchAndEarnDailyCap']).toInt().toString();
        _freeScrimRequiredController.text = _num(_adLimits['freeScrimAdsRequired']).toInt().toString();
        final referralConfigRes = await http.get(Uri.parse('$kDbUrl/appConfig/referral/bonusCoins.json?auth=${sessionToken}')).timeout(const Duration(seconds: 12));
        if (referralConfigRes.statusCode == 200 && referralConfigRes.body != 'null') {
          _referralBonusCoins = int.tryParse(referralConfigRes.body.replaceAll('"', '').trim()) ?? 250;
          _referralBonusController.text = _referralBonusCoins.toString();
        }
        _youtubeTasks = cfg['youtubeTasks'] is List ? (cfg['youtubeTasks'] as List).whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).where((x)=>x['enabled']==true).toList() : <Map<String,dynamic>>[];
        final rawChannelTasks = cfg['channelTasks'] is Map ? Map<String, dynamic>.from(cfg['channelTasks']) : <String, dynamic>{};
        _customChannelTasks = cfg['customTasks'] is Map ? {for (final entry in Map<String,dynamic>.from(cfg['customTasks']).entries) if (entry.value is Map) entry.key: Map<String,dynamic>.from(entry.value as Map)} : <String,Map<String,dynamic>>{};
        for (final key in const ['telegram', 'youtube', 'instagram']) {
          const taskDefaults = <String, Map<String, dynamic>>{
            'telegram': {'enabled': true, 'title': 'Join Telegram Community', 'subtitle': 'SK ESPORTS Official', 'url': 'https://t.me/SK_ESPORTSOFFICIAL', 'coins': 15},
            'youtube': {'enabled': true, 'title': 'Subscribe YouTube', 'subtitle': 'SK Sahid YT', 'url': 'https://youtube.com/@sk_sahidyt', 'coins': 15},
            'instagram': {'enabled': true, 'title': 'Follow Instagram', 'subtitle': 'SK Play Studio', 'url': 'https://www.instagram.com/', 'coins': 15},
          };
          final raw = rawChannelTasks[key] is Map ? Map<String, dynamic>.from(rawChannelTasks[key]) : <String, dynamic>{};
          final merged = <String, dynamic>{...taskDefaults[key]!, ...(_channelTasks[key] ?? <String, dynamic>{}), ...raw};
          _channelTasks[key] = merged;
          _channelTaskEnabled[key] = merged['enabled'] == true;
          final controllers = _channelTaskControllers[key];
          if (controllers != null) {
            controllers['title']!.text = (merged['title'] ?? '').toString();
            controllers['subtitle']!.text = (merged['subtitle'] ?? '').toString();
            controllers['url']!.text = (merged['url'] ?? '').toString();
            controllers['coins']!.text = (merged['coins'] ?? 25).toString();
          }
        }
        _initializeUnityAds();
        _aboutLinks = cfg['aboutLinks'] is List ? List.from(cfg['aboutLinks']) : [{'label':'Support DM','url':'https://t.me/SK_EsportsSupport'},{'label':'Official Telegram','url':'https://t.me/SK_ESPORTSOFFICIAL'},{'label':'YouTube - SK Sahid YT','url':'https://youtube.com/@sk_sahidyt'},{'label':'Instagram','url':'https://www.instagram.com/'}];
        _rulesText = cfg['rulesText']?.toString() ?? _rulesText;
      } else if (_aboutLinks.isEmpty) {
        _aboutLinks = [{'label':'Support DM','url':'https://t.me/SK_EsportsSupport'},{'label':'Official Telegram','url':'https://t.me/SK_ESPORTSOFFICIAL'},{'label':'YouTube - SK Sahid YT','url':'https://youtube.com/@sk_sahidyt'},{'label':'Instagram','url':'https://www.instagram.com/'}];
      }
      if (!isAdmin) {
        final referralsRes = await http.get(Uri.parse('$kDbUrl/referrals/${widget.uid}.json?auth=${sessionToken}')).timeout(const Duration(seconds: 15));
        if (referralsRes.statusCode != 200) throw Exception('Referral history read failed (HTTP ${referralsRes.statusCode}).');
        final referralRows = <Map<String, dynamic>>[];
        if (referralsRes.body != 'null') {
          final rawReferrals = jsonDecode(referralsRes.body);
          if (rawReferrals is Map) {
            rawReferrals.forEach((key, value) {
              if (value is Map) referralRows.add(<String, dynamic>{...Map<String, dynamic>.from(value), 'id': key.toString()});
            });
          } else if (rawReferrals is List) {
            for (var i = 0; i < rawReferrals.length; i++) {
              final value = rawReferrals[i];
              if (value is Map) referralRows.add(<String, dynamic>{...Map<String, dynamic>.from(value), 'id': i.toString()});
            }
          }
        }
        _referredPlayers = referralRows;
        final claimsRes = await http.get(Uri.parse('$kDbUrl/userTaskClaims/${widget.uid}.json?auth=$sessionToken')).timeout(const Duration(seconds: 15));
        final tasksRes = await http.get(Uri.parse('$kDbUrl/users/${widget.uid}/tasks.json?auth=$sessionToken')).timeout(const Duration(seconds: 15));
        if (claimsRes.statusCode != 200) throw Exception('Official task status read failed (HTTP ${claimsRes.statusCode}).');
        if (tasksRes.statusCode != 200) throw Exception('Permanent task status read failed (HTTP ${tasksRes.statusCode}).');
        final mergedClaims = claimsRes.body == 'null' ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecode(claimsRes.body) as Map);
        // Normalize legacy task IDs from the primary claim ledger during initial login sync too.
        for (final key in const ['telegram', 'telegram_join', 'youtube', 'youtube_subscribe', 'instagram', 'instagram_follow']) {
          final value = mergedClaims[key];
          if (value is Map) {
            final record = Map<String, dynamic>.from(value);
            if (record['claimed'] == true || (record['status'] ?? '').toString().toUpperCase() == 'CLAIMED') {
              final canonical = key.startsWith('telegram') ? 'telegram' : key.startsWith('youtube') ? 'youtube' : 'instagram';
              final existing = mergedClaims[canonical] is Map ? Map<String, dynamic>.from(mergedClaims[canonical]) : <String, dynamic>{};
              mergedClaims[canonical] = {...existing, ...record, 'status': 'CLAIMED', 'claimed': true};
            }
          }
        }
        if (tasksRes.body != 'null') {
          final permanentTasks = Map<String, dynamic>.from(jsonDecode(tasksRes.body) as Map);
          for (final key in const ['telegram', 'telegram_join', 'youtube', 'youtube_subscribe', 'instagram', 'instagram_follow']) {
            final value = permanentTasks[key];
            if (value is Map) {
              final record = Map<String, dynamic>.from(value);
              if (record['claimed'] == true || (record['status'] ?? '').toString().toUpperCase() == 'CLAIMED') {
                final canonical = key.startsWith('telegram') ? 'telegram' : key.startsWith('youtube') ? 'youtube' : 'instagram';
                final existing = mergedClaims[canonical] is Map ? Map<String, dynamic>.from(mergedClaims[canonical]) : <String, dynamic>{};
                mergedClaims[canonical] = {...existing, ...record, 'status': 'CLAIMED', 'claimed': true};
              }
            }
          }
        }
        _channelTaskClaims = mergedClaims;
      }
      _aboutLinksC.text = _aboutLinks.map((e) => e['label'].toString() + ' | ' + e['url'].toString()).join('\n');
      _rulesC.text = _rulesText;
    } catch (e) {
      if (mounted) _msg('Data load ruk gaya: ${e.toString().replaceAll('Exception: ', '')}');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<Map<String, dynamic>> _readMatchHisaab(String matchId, String title) async {
    final token = await _freshAdminToken();
    final uri = Uri.parse('$kDbUrl/match_hisaab/${Uri.encodeComponent(matchId)}.json')
        .replace(queryParameters: {'auth': token});
    final res = await http.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw Exception('Match hisaab read nahi hua (HTTP ${res.statusCode}).');
    if (res.body == 'null') {
      final fresh = <String, dynamic>{'title': title, 'collection': 0, 'prizeSent': 0, 'settled': false, 'status': 'OPEN', 'updatedAt': DateTime.now().millisecondsSinceEpoch};
      final put = await http.put(uri, body: jsonEncode(fresh)).timeout(const Duration(seconds: 15));
      if (put.statusCode < 200 || put.statusCode >= 300) throw Exception('Match hisaab create nahi hua (HTTP ${put.statusCode}).');
      return fresh;
    }
    return Map<String, dynamic>.from(jsonDecode(res.body) as Map);
  }

  Future<void> _addMatchCollection(String matchId, String title, int amount) async {
    final data = await _readMatchHisaab(matchId, title);
    if (data['settled'] == true) throw Exception('Yeh match already settled hai; collection accept nahi ho sakta.');
    final total = _num(data['collection']) + amount;
    final res = await http.patch(Uri.parse('$kDbUrl/match_hisaab/$matchId.json?auth=${widget.token}'), body: jsonEncode({'title': title, 'collection': total, 'prizeSent': _num(data['prizeSent']), 'updatedAt': DateTime.now().millisecondsSinceEpoch}));
    if (res.statusCode < 200 || res.statusCode >= 300) throw Exception('Match collection update nahi hua.');
    if (mounted && isSuperAdmin) setState(() {
      final i = _matchAccounts.indexWhere((x) => x['id'].toString() == matchId);
      final row = {'id': matchId, ...data, 'title': title, 'collection': total};
      if (i >= 0) _matchAccounts[i] = row; else _matchAccounts.insert(0, row);
    });
  }

  Future<void> _addMatchPrize(String matchId, String title, int amount) async {
    if (!isSuperAdmin) throw Exception('Prize sirf Super Admin bhej sakta hai.');
    final data = await _readMatchHisaab(matchId, title);
    if (data['settled'] == true) throw Exception('Match settled hai; prize entry lock hai.');
    final total = _num(data['prizeSent']) + amount;
    final res = await http.patch(Uri.parse('$kDbUrl/match_hisaab/$matchId.json?auth=${widget.token}'), body: jsonEncode({'title': title, 'collection': _num(data['collection']), 'prizeSent': total, 'updatedAt': DateTime.now().millisecondsSinceEpoch}));
    if (res.statusCode < 200 || res.statusCode >= 300) throw Exception('Prize hisaab update nahi hua.');
    if (mounted && isSuperAdmin) setState(() {
      final i = _matchAccounts.indexWhere((x) => x['id'].toString() == matchId);
      final row = {'id': matchId, ...data, 'title': title, 'prizeSent': total};
      if (i >= 0) _matchAccounts[i] = row; else _matchAccounts.insert(0, row);
    });
  }

  Future<void> _transferMatchProfit(Map account) async {
    if (!isSuperAdmin) return;
    final id = account['id'].toString();
    try {
      final match = _matches.firstWhere((m) => m['id'].toString() == id, orElse: () => account['match'] is Map ? Map.from(account['match']) : <String, dynamic>{'id': id, 'title': account['title'], 'fee': 0, 'joined': 0, 'players': {}});
      final data = await _refreshMatchHisaabFromRoster(match);
      final expenses = _matchExpenses(data);
      final netProfit = _num(data['collection']) - _num(data['prizeSent']) - expenses;
      final skShare = netProfit > 0 ? (netProfit * 0.75).round() : 0;
      final alreadyTransferred = _num(data['transferredAmount']);
      final availableProfit = skShare - alreadyTransferred;
      if (availableProfit <= 0) return _msg('Koi naya Net Profit transfer ke liye available nahi hai.');
      final walletRes = await http.get(Uri.parse('$kDbUrl/users/${widget.uid}.json?auth=${widget.token}'));
      if (walletRes.statusCode != 200 || walletRes.body == 'null') throw Exception('Super Admin wallet read nahi hua.');
      final userData = jsonDecode(walletRes.body) as Map;
      final newBalance = _num(userData['wallet']) + availableProfit;
      final txnId = DateTime.now().microsecondsSinceEpoch.toString();
      final now = DateTime.now();
      final dt = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
      final newTransferred = alreadyTransferred + availableProfit;
      final fullyTransferred = newTransferred >= skShare;
      final patch = <String, dynamic>{
        'users/${widget.uid}/wallet': newBalance,
        'users/${widget.uid}/txns/$txnId': {'title': 'Match Profit Transfer', 'sub': '${data['title'] ?? account['title']} • $dt', 'amt': availableProfit, 'status': 'CREDITED', 'time': dt},
        'match_hisaab/$id/transferred': fullyTransferred,
        'match_hisaab/$id/transferredAmount': newTransferred,
        'match_hisaab/$id/transferredAt': now.millisecondsSinceEpoch,
        'match_hisaab/$id/settled': fullyTransferred,
        'match_hisaab/$id/status': fullyTransferred ? 'Settled ✅' : 'PARTIALLY TRANSFERRED',
      };
      final transferRes = await http.patch(Uri.parse('$kDbUrl/.json?auth=${widget.token}'), body: jsonEncode(patch));
      if (transferRes.statusCode < 200 || transferRes.statusCode >= 300) throw Exception('Profit transfer atomic update fail hua (${transferRes.statusCode}). Wallet/settlement update nahi hua.');
      if (mounted) setState(() { _wallet = newBalance; _txns.insert(0, {'id': txnId, 'title': 'Match Profit Transfer', 'sub': '${data['title'] ?? account['title']} • $dt', 'amt': availableProfit, 'status': 'CREDITED', 'time': dt}); });
      _msg('₹$availableProfit main wallet mein transfer ho gaya.');
      await _sync();
    } catch (e) { _msg(e.toString().replaceAll('Exception: ', '')); }
  }

  Future<void> _confirmDeleteMatchAccount(Map account) async {
    if (!isSuperAdmin) return;
    final id = account['id']?.toString() ?? '';
    if (id.isEmpty) return _msg('Match record ID nahi mila.');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Match Hisaab?'),
        content: Text("${account['title'] ?? 'Match'} ka collection/profit record permanently delete ho jayega."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    final res = await http.delete(Uri.parse('$kDbUrl/match_hisaab/$id.json?auth=${widget.token}'));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (mounted) setState(() => _matchAccounts.removeWhere((x) => x['id'].toString() == id));
      _msg('Match hisaab record delete ho gaya.');
    } else {
      _msg('Record delete nahi hua. Firebase Rules check karein.');
    }
  }


  Future<void> _deleteFinanceMatch(Map account) async {
    if (!isSuperAdmin) return;
    final id = (account['id'] ?? '').toString();
    if (id.isEmpty) return _msg('Match ID nahi mila.');
    final title = (account['title'] ?? 'Match').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Match?'),
        content: Text('$title match aur uska finance hisaab permanently delete ho jayega. Is action ko undo nahi kiya ja sakta.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Match'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final matchRes = await http.delete(Uri.parse('$kDbUrl/matches/$id.json?auth=${widget.token}')).timeout(const Duration(seconds: 15));
      if (matchRes.statusCode < 200 || matchRes.statusCode >= 300) {
        throw Exception('Match delete failed (HTTP ${matchRes.statusCode})');
      }
      final hisaabRes = await http.delete(Uri.parse('$kDbUrl/match_hisaab/$id.json?auth=${widget.token}')).timeout(const Duration(seconds: 15));
      if (hisaabRes.statusCode < 200 || hisaabRes.statusCode >= 300) {
        throw Exception('Match deleted, but finance hisaab delete failed (HTTP ${hisaabRes.statusCode})');
      }
      if (mounted) {
        setState(() {
          _matches.removeWhere((m) => (m['id'] ?? '').toString() == id);
          _matchAccounts.removeWhere((a) => (a['id'] ?? '').toString() == id);
        });
      }
      _msg('Match aur uska finance hisaab delete ho gaya.');
      await _sync();
    } catch (e) {
      _msg(e.toString().replaceAll('Exception: ', ''));
    }
  }

  Future<void> _showMatchHisaab(Map match) async {
    if (!isAdmin) return;
    final id = match['id'].toString();
    final title = match['title']?.toString() ?? 'Match';
    Map<String, dynamic> data;
    try {
      data = await _refreshMatchHisaabFromRoster(match);
    } catch (e) {
      _msg(e.toString().replaceAll('Exception: ', ''));
      return;
    }
    if (!mounted) return;
    bool transferring = false;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final collection = _num(data['collection']);
          final prize = _num(data['prizeSent']);
          final profit = collection - prize - _matchExpenses(data);
          final skShare = profit > 0 ? (profit * 0.75).round() : 0;
          final transferredAmount = _num(data['transferredAmount']);
          final available = skShare - transferredAmount;
          return AlertDialog(
            title: Text('₹ Hisaab • $title', style: const TextStyle(fontSize: 16)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _hisaabRow('Total Collection', collection, const Color(0xFF10B981)),
                _hisaabRow('Prize Sent', prize, const Color(0xFFF59E0B)),
                _hisaabRow('Match Expenses', _matchExpenses(data), Colors.redAccent),
                const Divider(),
                _hisaabRow('Net Profit', profit, profit >= 0 ? const Color(0xFF10B981) : Colors.redAccent),
                _hisaabRow('Admins Pool • 25%', profit > 0 ? (profit * 0.25).round() : 0, Colors.amber),
                _hisaabRow('SK eSports Share • 75%', profit > 0 ? (profit * 0.75).round() : 0, const Color(0xFF10B981)),
                if (transferredAmount > 0) _hisaabRow('Already Transferred', transferredAmount, Colors.lightBlueAccent),
                if (available > 0 && transferredAmount > 0) _hisaabRow('Available to Transfer', available, const Color(0xFF10B981)),
                if (data['transferred'] == true && available <= 0)
                  const Padding(padding: EdgeInsets.only(top: 8), child: Text('Profit transferred ✅', style: TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold))),
                if (isSuperAdmin) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: available > 0 && !transferring ? () async {
                        setDialogState(() => transferring = true);
                        await _transferMatchProfit({'id': id, 'title': title, 'match': match});
                        try {
                          final latest = await _readMatchHisaab(id, title);
                          if (ctx.mounted) setDialogState(() { data = latest; transferring = false; });
                        } catch (_) {
                          if (ctx.mounted) setDialogState(() => transferring = false);
                        }
                      } : null,
                      icon: transferring ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.account_balance_wallet),
                      label: const Text('Transfer Profit to Main Wallet'),
                    ),
                  ),
                ],
              ],
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
          );
        },
      ),
    );
  }

  Widget _hisaabRow(String label, int amount, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label)),
          Text('₹$amount', style: TextStyle(color: color, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }


  Future<List<Map<String, dynamic>>> _loadRegisteredAdmins() async {
    final r = await http.get(Uri.parse('$kDbUrl/config/adminDirectory.json?auth=${widget.token}'));
    if (r.statusCode != 200 || r.body == 'null') throw Exception('Admin list unavailable. Super Admin app refresh karein.');
    final raw = jsonDecode(r.body);
    if (raw is! List) throw Exception('Admin directory invalid.');
    final list = raw.whereType<Map>().map((e) => Map<String,dynamic>.from(e)).where((e) => (e['uid'] ?? '').toString().isNotEmpty && (e['isSuperAdmin'] == true || e['role'] == 'coadmin')).toList();
    if (list.isEmpty) throw Exception('Koi Admin/Co-Admin registered nahi hai.');
    return list;
  }

  Future<void> _refreshAdminDirectory() async {
    if (!isSuperAdmin) return;
    final list = <Map<String,dynamic>>[], seen = <String>{};
    for (final u in _users) {
      final uid = (u['uid'] ?? '').toString(), email = (u['email'] ?? '').toString();
      final sup = email.toLowerCase() == kAdmin.toLowerCase() || uid == widget.uid;
      if (uid.isEmpty || (!sup && u['role'] != 'coadmin') || !seen.add(uid)) continue;
      list.add({'uid':uid,'name':(u['ign'] ?? u['name'] ?? (sup ? 'SK eSports' : 'Admin')).toString(),'email':email,'role':sup ? 'superadmin' : 'coadmin','isSuperAdmin':sup});
    }
    if (!seen.contains(widget.uid)) list.insert(0, {'uid':widget.uid,'name':_ign,'email':widget.email,'role':'superadmin','isSuperAdmin':true});
    final r = await http.patch(Uri.parse('$kDbUrl/config.json?auth=${widget.token}'), body: jsonEncode({'adminDirectory':list}));
    if (r.statusCode < 200 || r.statusCode >= 300) _msg('Admin directory update failed.');
  }

  int _matchIndividualPlayerCount(Map match) {
    final ps=match['players'] is Map?match['players'] as Map:<dynamic,dynamic>{};
    var total=0;
    for(final p in ps.values){if(p is Map){final members=p['members'];total+=members is List?members.length:1;}}
    return total;
  }

  List<Map<String,dynamic>> _adminLeaderboardRows(Map match) {
    final players = match['players'] is Map ? match['players'] as Map : <dynamic,dynamic>{};
    final groups = <String,Map<String,dynamic>>{}, ids = <String,int>{};
    // Show every admin configured for this match, even before the first player votes.
    final configured = match['votingAdmins'] is List ? match['votingAdmins'] as List : const [];
    for (final item in configured) {
      if (item is! Map) continue;
      final uid = (item['uid'] ?? '').toString();
      if (uid.isEmpty) continue;
      groups[uid] = {'uid':uid,'name':item['name'] ?? 'Admin','count':0,'players':<Map<String,dynamic>>[]};
    }
    for (final e in players.entries) {
      final p = e.value is Map ? Map<String,dynamic>.from(e.value as Map) : <String,dynamic>{};
      final members = p['members'] is List ? p['members'] as List : [p];
      for (final x in members) { if (x is Map) { final id=(x['bgmiId'] ?? '').toString(); if(id.isNotEmpty) ids[id]=(ids[id] ?? 0)+1; } }
      final aid=(p['selectedAdminUid'] ?? '').toString(); if(aid.isEmpty) continue;
      final row=groups.putIfAbsent(aid,()=>{'uid':aid,'name':p['selectedAdminName'] ?? 'Admin','count':0,'players':<Map<String,dynamic>>[]});
      row['count']=_num(row['count'])+members.length;
      (row['players'] as List).add({'ign':p['ign'] ?? 'Player','slot':p['slotNumber'] ?? 0,'members':members});
    }
    for(final row in groups.values) { for(final p in row['players'] as List) {
      p['duplicateIds']=(p['members'] as List).whereType<Map>().map((x)=>(x['bgmiId'] ?? '').toString()).where((id)=>id.isNotEmpty && (ids[id] ?? 0)>1).toSet().toList();
    }}
    return groups.values.toList()..sort((a,b)=>_num(b['count']).compareTo(_num(a['count'])));
  }

  void _showAdminSelectionLeaderboard(Map match) {
    if(!isAdmin) return;
    final rows=_adminLeaderboardRows(match);
    showDialog(context:context,builder:(ctx)=>AlertDialog(
      title:Text('Admin Selection • '+(match['title'] ?? 'Match').toString()),
      content:SizedBox(width:double.maxFinite,height:430,child:rows.isEmpty?const Center(child:Text('No admin selection data yet.')):ListView(children:[
        Text('Total slots: '+_matchPlayerCount(match).toString()),
        ...rows.map((r)=>Card(child:Padding(padding:const EdgeInsets.all(9),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[Expanded(child:Text(r['name'].toString(),style:const TextStyle(fontWeight:FontWeight.bold))),Text(r['count'].toString()+' Players',style:const TextStyle(color:Color(0xFF10B981)))]),
          const Divider(),
          ...(r['players'] as List).map((p)=>Text('Slot #'+p['slot'].toString()+' • '+p['ign'].toString()+'\n'+(p['members'] as List).whereType<Map>().map((x)=>x['ign'].toString()+' • '+x['bgmiId'].toString()+((p['duplicateIds'] as List).contains((x['bgmiId'] ?? '').toString())?' ⚠ DUPLICATE ID':'')).join('\n'),style:const TextStyle(fontSize:11))),
        ])))),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))],
    ));
  }


  int _matchExpenses(Map h){final e=h['expenses'];if(e is Map)return e.values.whereType<Map>().fold<int>(0,(n,x)=>n+_num(x['amount']));return 0;}

  Future<bool> _addMatchExpense(Map m) async {
    if (!isSuperAdmin) {
      _msg('Only Super Admin can add match expenses.');
      return false;
    }
    final amountController = TextEditingController();
    final reasonController = TextEditingController();
    final proofController = TextEditingController();
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Add Expense • ${m['title'] ?? 'Match'}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: amountController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount ₹')),
              TextField(controller: reasonController, decoration: const InputDecoration(labelText: 'Reason / Description')),
              TextField(controller: proofController, decoration: const InputDecoration(labelText: 'UTR / Proof (optional)')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final amount = _num(amountController.text);
                final reason = reasonController.text.trim();
                if (amount <= 0 || reason.isEmpty) {
                  _msg('Amount and reason required.');
                  return;
                }
                try {
                  final id = (m['id'] ?? '').toString();
                  if (id.isEmpty) throw Exception('Match ID missing.');
                  final current = await _readMatchHisaab(id, (m['title'] ?? 'Match').toString());
                  if (current['settled'] == true) throw Exception('Match already settled hai.');
                  final response = await http.post(
                    Uri.parse('$kDbUrl/match_hisaab/$id/expenses.json?auth=${widget.token}'),
                    body: jsonEncode({
                      'amount': amount,
                      'note': reason,
                      'proof': proofController.text.trim(),
                      'createdAt': DateTime.now().millisecondsSinceEpoch,
                      'createdBy': widget.uid,
                    }),
                  ).timeout(const Duration(seconds: 20));
                  if (response.statusCode < 200 || response.statusCode >= 300) {
                    throw Exception('Expense save failed (HTTP ${response.statusCode}): ${response.body}');
                  }
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  _msg(e.toString().replaceFirst('Exception: ', ''));
                }
              },
              child: const Text('Save Expense'),
            ),
          ],
        ),
      );
      if (saved == true) {
        await _sync();
        _msg('Expense successfully added to this match.');
        return true;
      }
      return false;
    } finally {
      amountController.dispose();
      reasonController.dispose();
      proofController.dispose();
    }
  }

  Future<void> _payAdminShare(Map m,Map<String,dynamic> admin) async {
    if(!isSuperAdmin)return;
    final id=m['id'].toString(),uid=(admin['uid']??'').toString();
    try{final fresh=_matches.firstWhere((x)=>x['id'].toString()==id,orElse:()=>m),h=await _refreshMatchHisaabFromRoster(fresh),pays=h['adminPayments'] is Map?h['adminPayments'] as Map:<dynamic,dynamic>{};if(pays[uid] is Map&&pays[uid]['status']=='PAID')return _msg('Already Paid.');final row=_adminLeaderboardRows(fresh).firstWhere((x)=>x['uid'].toString()==uid,orElse:()=> <String,dynamic>{}),count=_num(row['count']),total=_matchIndividualPlayerCount(fresh),net=_num(h['collection'])-_num(h['prizeSent'])-_matchExpenses(h);if(count<=0||total<=0||net<=0)return _msg('Positive Net Profit required.');final amount=(net*.25*count/total).round(),ur=await http.get(Uri.parse('$kDbUrl/users/$uid.json?auth=${widget.token}'));if(ur.statusCode!=200||ur.body=='null')throw Exception('Admin wallet read failed.');final user=jsonDecode(ur.body) as Map,now=DateTime.now(),txn=DateTime.now().microsecondsSinceEpoch.toString();final payment={'uid':uid,'name':admin['name']??row['name']??'Admin','playerCount':count,'totalPlayers':total,'netProfitPercent':25*count/total,'amount':amount,'status':'PAID','paidAt':now.millisecondsSinceEpoch,'paidBy':widget.uid};final patch=<String,dynamic>{'users/$uid/wallet':_num(user['wallet'])+amount,'users/$uid/txns/$txn':{'title':'Match Admin Share','sub':(fresh['title']??'Match').toString(),'amt':amount,'status':'CREDITED','createdAt':now.millisecondsSinceEpoch},'match_hisaab/$id/adminPayments/$uid':payment};final r=await http.patch(Uri.parse('$kDbUrl/.json?auth=${widget.token}'),body:jsonEncode(patch));if(r.statusCode<200||r.statusCode>=300)throw Exception('Payout failed '+r.body);_msg('₹'+amount.toString()+' credited.');await _sync();}catch(e){_msg(e.toString().replaceAll('Exception: ',''));}
  }



  Widget _profileLine(String label, String value, IconData icon) => Row(children: [
    Icon(icon, size: 16, color: const Color(0xFF38BDF8)), const SizedBox(width: 9),
    Text('$label  ', style: const TextStyle(color: Color(0xFF64748B), fontSize: 9, fontWeight: FontWeight.w900)),
    Expanded(child: Text(value, style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 12, fontWeight: FontWeight.w600))),
  ]);

  Future<void> _editPlayerProfile() async {
    final realC=TextEditingController(text:_realName), nameC=TextEditingController(text:_ign), bgmiC=TextEditingController(text:_bgmiId=='Not Set'?'':_bgmiId), upiC=TextEditingController(text:_upiId), holderC=TextEditingController(text:_payoutHolder), accountC=TextEditingController(text:_payoutAccount), ifscC=TextEditingController(text:_payoutIfsc);
    String gender=_gender, type=_payoutType;
    final saved=await showDialog<bool>(context:context,builder:(dc)=>StatefulBuilder(builder:(ctx,refresh)=>AlertDialog(backgroundColor:const Color(0xFF0D141F),title:const Text('Edit Player Profile'),content:SizedBox(width:420,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:realC,decoration:const InputDecoration(labelText:'Real Name')),
      TextField(controller:nameC,decoration:const InputDecoration(labelText:'BGMI Name')),
      TextField(controller:bgmiC,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'BGMI ID')),
      DropdownButtonFormField<String>(value:gender,decoration:const InputDecoration(labelText:'Gender'),items:const ['Male','Female','Other','Prefer not to say'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>refresh(()=>gender=v??gender)),
      DropdownButtonFormField<String>(value:type,decoration:const InputDecoration(labelText:'Default payout method'),items:const ['UPI','BANK'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>refresh(()=>type=v??type)),
      if(type=='UPI') TextField(controller:upiC,decoration:const InputDecoration(labelText:'Default UPI ID')),
      if(type=='BANK') ...[TextField(controller:holderC,decoration:const InputDecoration(labelText:'Account Holder Name')),TextField(controller:accountC,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Account Number')),TextField(controller:ifscC,textCapitalization:TextCapitalization.characters,decoration:const InputDecoration(labelText:'IFSC'))],
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(dc,false),child:const Text('Cancel')),ElevatedButton(onPressed:()=>Navigator.pop(dc,true),child:const Text('Save Profile'))])));
    if(saved==true){
      final real=realC.text.trim(),name=nameC.text.trim(),bgmi=bgmiC.text.trim(),upi=upiC.text.trim(),holder=holderC.text.trim(),account=accountC.text.trim(),ifsc=ifscC.text.trim().toUpperCase();
      if(name.isEmpty) _msg('BGMI Name empty nahi ho sakta.');
      else if(type=='UPI'&&upi.isNotEmpty&&!upi.contains('@')) _msg('Valid UPI ID dalein.');
      else if(type=='BANK'&&(holder.isEmpty||account.isEmpty||ifsc.length<8)) _msg('Valid bank details dalein.');
      else try {
        final data=<String,dynamic>{'realName':real,'ign':name,'bgmiId':bgmi.isEmpty?'Not Set':bgmi,'gender':gender,'payoutType':type,'upiId':type=='UPI'?upi:'','payoutHolder':type=='BANK'?holder:'','payoutAccount':type=='BANK'?account:'','payoutIfsc':type=='BANK'?ifsc:''};
        final r=await http.patch(Uri.parse('$kDbUrl/users/${widget.uid}.json?auth=${widget.token}'),body:jsonEncode(data));
        if(r.statusCode<200||r.statusCode>=300) throw Exception('Profile update failed (HTTP ${r.statusCode}).');
        if(mounted)setState(()=>{_realName=real,_ign=name,_bgmiId=bgmi.isEmpty?'Not Set':bgmi,_gender=gender,_payoutType=type,_upiId=type=='UPI'?upi:'',_payoutHolder=type=='BANK'?holder:'',_payoutAccount=type=='BANK'?account:'',_payoutIfsc=type=='BANK'?ifsc:''});
        _msg('Profile updated successfully.');
      } catch(err){_msg(err.toString().replaceAll('Exception: ',''));}
    }
    realC.dispose();nameC.dispose();bgmiC.dispose();upiC.dispose();holderC.dispose();accountC.dispose();ifscC.dispose();
  }


  Future<void> _showCoinConversion() async {
    final amountC=TextEditingController();
    String requestId='${DateTime.now().microsecondsSinceEpoch}${math.Random.secure().nextInt(100000000).toString().padLeft(8,'0')}';
    bool busy=false, initialLoad=false;
    int? pendingAmount;
    List<Map<String,dynamic>> events=[];
    String error='';
    Future<void> load(void Function(void Function()) update) async {
      try {
        final token=await _freshAdminToken();
        final r=await http.get(Uri.parse('https://sk-esports-reward-api.sahidkhanmewati02.workers.dev/coins/history'),headers:{'Authorization':'Bearer $token'}).timeout(const Duration(seconds:20));
        if(r.statusCode!=200) throw Exception('History unavailable (HTTP ${r.statusCode})');
        final data=jsonDecode(r.body) as Map;
        update(()=>events=(data['events'] as List).map((e)=>Map<String,dynamic>.from(e as Map)).toList());
      } catch(e){if(mounted) update(()=>error=e.toString());}
    }
    await showModalBottomSheet<void>(
      context:context,isScrollControlled:true,backgroundColor:const Color(0xFF0D141F),
      builder:(ctx)=>StatefulBuilder(builder:(ctx,update){
        if(!initialLoad){initialLoad=true;Future.microtask(()=>load(update));}
        return Padding(padding:EdgeInsets.fromLTRB(20,20,20,MediaQuery.of(ctx).viewInsets.bottom+20),child:SafeArea(child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Convert & Coin History',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
          const SizedBox(height:12),Text('Balance: $_coins coins  •  ₹$_wallet'),
          const Text('1000 coins = ₹10. Minimum 1000 coins.'),
          TextField(controller:amountC,keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],onChanged:(_)=>update((){}),decoration:const InputDecoration(labelText:'Coins to convert')),
          Text('You receive ₹${((int.tryParse(amountC.text)??0)/100).toStringAsFixed(2)}'),
          const SizedBox(height:10),
          SizedBox(width:double.infinity,child:FilledButton(onPressed:busy?null:() async {
            final amount=int.tryParse(amountC.text)??0;
            if(amount<1000||amount>_coins){update(()=>error='1000 ya usse zyada aur available balance tak coins daalo.');return;}
            if(pendingAmount!=null && pendingAmount!=amount){update(()=>error='Pehle wahi amount retry karo; result confirm nahi hua hai.');return;}
            pendingAmount=amount;
            update((){busy=true;error='';});
            try {
              final token=await _freshAdminToken();
              final r=await http.post(Uri.parse('https://sk-esports-reward-api.sahidkhanmewati02.workers.dev/coins/convert'),headers:{'Authorization':'Bearer $token','Content-Type':'application/json'},body:jsonEncode({'amount':amount,'requestId':requestId})).timeout(const Duration(seconds:25));
              final data=jsonDecode(r.body) as Map;
              if(r.statusCode!=200) throw Exception(data['error']??'Conversion failed');
              if(mounted)setState((){_coins=_num(data['coins']);_wallet=_num(data['wallet']);});
              amountC.clear();
              pendingAmount=null;
              requestId='${DateTime.now().microsecondsSinceEpoch}${math.Random.secure().nextInt(100000000).toString().padLeft(8,'0')}';
              if(ctx.mounted)update(()=>error='Conversion successful');
              if(ctx.mounted)await load(update);
            } catch(e){if(ctx.mounted)update(()=>error=e.toString());}
            finally{if(ctx.mounted)update(()=>busy=false);}
          },child:Text(busy?'Processing…':'Convert to cash'))),
          if(error.isNotEmpty) Text(error,style:const TextStyle(color:Color(0xFFF59E0B))),
          const Divider(),Row(children:[const Expanded(child:Text('Coin history',style:TextStyle(fontWeight:FontWeight.bold))),TextButton(onPressed:()=>load(update),child:const Text('Refresh'))]),
          if(events.isEmpty) const Text('No recorded coin history. Tap Refresh to load.'),
          for(final e in events) ListTile(contentPadding:EdgeInsets.zero,title:Text(e['source'].toString()),subtitle:Text(DateTime.fromMillisecondsSinceEpoch(_num(e['createdAt'])).toLocal().toString().split('.').first),trailing:Text('${_num(e['coinAmount'])>0?'+':''}${e['coinAmount']} coins')),
        ]))));
      }),
    );
    amountC.dispose();
  }

  Widget _headerPill(IconData icon, String value, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
    decoration: BoxDecoration(color: const Color(0xFF131E2E), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFF1D2F45))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 13, color: accent), const SizedBox(width: 4), Text(value, style: TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w900))]),
  );

  Widget _compactMatchStat(String label, String value, Color accent) => Padding(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: TextStyle(color: accent, fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: .5)), const SizedBox(height: 3), Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900))]));

  Widget _matchStat(String label, String value, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    decoration: BoxDecoration(color: const Color(0xFF131E2E), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFF1D2F45))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 8, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4), Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: accent, fontSize: 14, fontWeight: FontWeight.w900)),
    ]),
  );

  Widget _earnPage() {
    const tabs = ['Tasks', 'Watch & Earn', 'YouTube Video', 'Invite'];
    final official = const ['telegram', 'youtube', 'instagram'];
    Widget officialCard(String taskKey) {
      final task = _channelTasks[taskKey] ?? <String, dynamic>{};
      final state = _channelTaskClaims[taskKey] is Map ? Map<String, dynamic>.from(_channelTaskClaims[taskKey]) : <String, dynamic>{};
      final status = (state['status'] ?? '').toString().toUpperCase();
      final enabled = task['enabled'] == true;
      final claimed = status == 'CLAIMED' || state['claimed'] == true;
      final pending = status == 'PENDING';
      final pendingAt = _num(state['adCompletedAt']);
      final retryAvailable = pending && pendingAt > 0 && DateTime.now().millisecondsSinceEpoch - pendingAt >= 30000;
      final joined = status == 'JOINED';
      final actionLabel = claimed ? 'JOINED' : pending ? (retryAvailable ? 'RETRY CLAIM' : 'VERIFYING') : joined ? 'CLAIM' : 'JOIN';
      return Container(
        margin: const EdgeInsets.only(bottom:10),
        decoration: BoxDecoration(color:const Color(0xFF0D141F),border:Border.all(color:const Color(0xFF1D2F45)),borderRadius:BorderRadius.circular(14)),
        child: ListTile(
          leading: const CircleAvatar(backgroundColor:Color(0x1A56C9F5),child:Icon(Icons.task_alt,color:Color(0xFF38BDF8))),
          title:Text((task['title'] ?? taskKey).toString(),style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700)),
          subtitle:Text('${task['subtitle'] ?? ''} • +${_num(task['coins'])} Coins',style:const TextStyle(color:Color(0xFF94A3B8),fontSize:11)),
          trailing: ElevatedButton(
            onPressed: !enabled || claimed || (pending && !retryAvailable) ? null : () => _openOfficialChannelTask(taskKey),
            style: ElevatedButton.styleFrom(backgroundColor: claimed ? const Color(0xFF334155) : const Color(0xFF10B981), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 13)),
            child: Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
          ),
        ),
      );
    }
    final cap = _num(_adsConfig['dailyCap']) > 0 ? _num(_adsConfig['dailyCap']) : 20;
    final cooldown = _num(_adsConfig['cooldownSeconds']) > 0 ? _num(_adsConfig['cooldownSeconds']) : 5;
    final offers = _adsConfig['offerwallTasks'] is List ? (_adsConfig['offerwallTasks'] as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).where((e)=>e['enabled']==true).toList() : <Map<String,dynamic>>[];
    return ListView(padding:const EdgeInsets.fromLTRB(14,12,14,20),children:[
      Container(padding:const EdgeInsets.all(15),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF102A29),Color(0xFF131E2E)]),borderRadius:BorderRadius.circular(16),border:Border.all(color:const Color(0xFF1D4B45))),child:Row(children:const[
        Icon(Icons.workspace_premium,color:Color(0xFFF59E0B),size:28),SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('SK ESPORTS EARN CENTER',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w900,letterSpacing:.4)),
          SizedBox(height:4),Text('Official Tasks • Rewarded Ads • YouTube',style:TextStyle(color:Color(0xFF94A3B8),fontSize:11)),
        ])),
      ])),
      const SizedBox(height:12),
      Container(padding:const EdgeInsets.all(5),decoration:BoxDecoration(color:const Color(0xFF0D141F),border:Border.all(color:const Color(0xFF1D2F45)),borderRadius:BorderRadius.circular(13)),child:Row(children:List.generate(tabs.length,(i)=>Expanded(child:InkWell(
        borderRadius:BorderRadius.circular(10),onTap:(){ ScaffoldMessenger.of(context).clearSnackBars(); setState(()=>_earnTab=i); },
        child:AnimatedContainer(duration:const Duration(milliseconds:180),padding:const EdgeInsets.symmetric(vertical:11,horizontal:3),decoration:BoxDecoration(color:_earnTab==i?const Color(0xFF10B981).withOpacity(.16):Colors.transparent,borderRadius:BorderRadius.circular(10)),
          child:Text(tabs[i],textAlign:TextAlign.center,style:TextStyle(fontSize:11,fontWeight:FontWeight.bold,color:_earnTab==i?const Color(0xFF10B981):const Color(0xFF94A3B8))),
        ),
      ))))),
      const SizedBox(height:12),
      if(_earnTab==0)...[
        const Text('OFFICIAL CHANNEL TASKS',style:TextStyle(color:Color(0xFF38BDF8),fontWeight:FontWeight.w900,letterSpacing:.6)),
        const SizedBox(height:9),...official.where((key) => _channelTasks[key]?['enabled'] == true).map(officialCard),
        ..._customChannelTasks.entries.where((entry)=>!official.contains(entry.key) && entry.value['enabled']==true).map((entry)=>officialCard(entry.key)),
        const SizedBox(height:8),
        const Text('OFFERWALL & SURVEYS',style:TextStyle(color:Color(0xFF38BDF8),fontWeight:FontWeight.w900)),
        const SizedBox(height:8),
        if(offers.isEmpty) const Text('No live offerwall provider is configured yet.',style:TextStyle(color:Color(0xFF94A3B8),fontSize:12))
        else ...offers.map((offer)=>Container(margin:const EdgeInsets.only(bottom:8),decoration:BoxDecoration(color:const Color(0xFF0D141F),borderRadius:BorderRadius.circular(14),border:Border.all(color:const Color(0xFF1D2F45))),child:ListTile(
          leading:const Icon(Icons.card_giftcard,color:Color(0xFF10B981)),title:Text((offer['title']??'Offer').toString(),style:const TextStyle(color:Colors.white)),
          subtitle:Text((offer['description']??'').toString(),style:const TextStyle(color:Color(0xFF94A3B8),fontSize:11)),
          trailing:TextButton(onPressed:() async{final u=Uri.tryParse((offer['url']??'').toString());if(u!=null&&u.scheme=='https')await launchUrl(u,mode:LaunchMode.externalApplication);},child:const Text('OPEN')),
        ))),
      ] else if(_earnTab==1)...[
        Container(padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:const Color(0xFF0D141F),borderRadius:BorderRadius.circular(15),border:Border.all(color:const Color(0xFF1D2F45))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Row(children:[Icon(Icons.play_circle_fill,color:Color(0xFF10B981)),SizedBox(width:8),Text('WATCH ADS & EARN COINS',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w900))]),
          if (kDebugMode) ...[const SizedBox(height:8),Text(_unityStatus,style:const TextStyle(color:Color(0xFF94A3B8),fontSize:11))],
          const SizedBox(height:10),
          SizedBox(width:double.infinity,child:ElevatedButton.icon(onPressed:!_watchProgressLoaded?null:() => _showUnityRewarded(watchAndEarn: true),icon:const Icon(Icons.play_arrow),label:const Text('WATCH ADS & EARN COINS'),style:ElevatedButton.styleFrom(backgroundColor:const Color(0xFF10B981),foregroundColor:Colors.black))),
          Text('Today: ${_watchProgressLoaded ? _watchAndEarnCompletedToday.toString() : "…"}/${_num(_adLimits['watchAndEarnDailyCap']).toInt()} ads • Reset 5:00 AM IST',style:const TextStyle(color:Color(0xFF94A3B8),fontSize:10)),
          if (kDebugMode) Text('Cooldown: ${cooldown.toInt()}s • Cooldown: ${cooldown.toInt()}s • Game ID: 800451347 • ${_unityStatus}',style:const TextStyle(color:Color(0xFF94A3B8),fontSize:10)),

        ])),
      ] else if (_earnTab == 2) ...[
        if(_youtubeTasks.isEmpty) const Text('No active YouTube video tasks. Admin can publish a daily video in Links & Ads.',style:TextStyle(color:Color(0xFF94A3B8)))
        else ..._youtubeTasks.map((task)=>Container(margin:const EdgeInsets.only(bottom:9),decoration:BoxDecoration(color:const Color(0xFF0D141F),borderRadius:BorderRadius.circular(14),border:Border.all(color:const Color(0xFF1D2F45))),child:ListTile(
          leading:const Icon(Icons.smart_display,color:Color(0xFFFF5252),size:30),title:Text((task['title']??'Daily Video').toString(),style:const TextStyle(color:Colors.white)),
          subtitle:Text('Reward: ${_num(task["rewardCoins"])} coins',style:const TextStyle(color:Color(0xFF94A3B8),fontSize:11)),
          trailing:TextButton(onPressed:() async{final uri=Uri.tryParse((task['url']??'').toString());if(uri!=null&&uri.scheme=='https')await launchUrl(uri,mode:LaunchMode.externalApplication);},child:const Text('WATCH')),
        ))),

      ] else ...[
        _invitePage(),
      ],
    ]);
  }

  String _referralDate(dynamic value) {
    DateTime? date;
    if (value is num) date = DateTime.fromMillisecondsSinceEpoch(value.toInt());
    if (date == null && value != null) date = DateTime.tryParse(value.toString());
    if (date == null) return 'Date unavailable';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  bool _referralCredited(Map<String, dynamic> row) {
    final status = (row['status'] ?? row['bonusStatus'] ?? '').toString().toUpperCase();
    return row['credited'] == true || row['bonusCredited'] == true || status == 'CREDITED' || status == 'BONUS_CREDITED';
  }

  Future<void> _showReferralHistory() async {
    final rows = List<Map<String, dynamic>>.from(_referredPlayers);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0D141F),
        title: Text('Referral History (${rows.length})', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
        content: SizedBox(
          width: double.maxFinite, height: 420,
          child: rows.isEmpty
              ? const Center(child: Text('Abhi koi referred player nahi hai.', style: TextStyle(color: Color(0xFF94A3B8))))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final row = rows[i];
                    final done = _referralCredited(row);
                    final name = (row['ign'] ?? row['playerName'] ?? row['name'] ?? row['handle'] ?? 'Player').toString();
                    return ListTile(
                      dense: true,
                      title: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      subtitle: Text('Joined: ${_referralDate(row['joinedAt'] ?? row['createdAt'] ?? row['timestamp'])}', style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11)),
                      trailing: Text(done ? 'Credited +$_referralBonusCoins Coins' : 'Pending',
                        style: TextStyle(color: done ? const Color(0xFF10B981) : const Color(0xFFF59E0B), fontSize: 10, fontWeight: FontWeight.w800)),
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  Future<void> _shareInvite() async {
    const inviteUrl = 'https://skesports.app/invite?code=SKSAHID';
    await Share.share('Join SK ESPORTS with my invite code SKSAHID: $inviteUrl');
  }

  Widget _invitePage() {
    const inviteUrl = 'https://skesports.app/invite?code=SKSAHID';
    final creditedCount = _referredPlayers.where(_referralCredited).length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
      children: [
        Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF123B35),Color(0xFF0D141F)]),borderRadius:BorderRadius.circular(15),border:Border.all(color:const Color(0xFF1D4B45))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Row(children:[Icon(Icons.people_alt,color:Color(0xFF10B981)),SizedBox(width:8),Text('REFER & EARN',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w900))]),
          const SizedBox(height:10),
          Row(children:[
            Expanded(child:Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Colors.black.withOpacity(.22),borderRadius:BorderRadius.circular(10)),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('YOUR REFERRAL CODE',style:TextStyle(color:Color(0xFF94A3B8),fontSize:9,fontWeight:FontWeight.bold)),
              SizedBox(height:4),Text('SKSAHID',style:TextStyle(color:Color(0xFFF59E0B),fontSize:20,fontWeight:FontWeight.w900,letterSpacing:1.4)),
            ]))),
            const SizedBox(width:8),
            ElevatedButton.icon(onPressed:() async{await Clipboard.setData(const ClipboardData(text:'SKSAHID'));if(mounted)_msg('Referral code copied!');},icon:const Icon(Icons.copy,size:15),label:const Text('COPY'),style:ElevatedButton.styleFrom(backgroundColor:const Color(0xFF10B981),foregroundColor:Colors.black)),
          ]),
        ])),
        const SizedBox(height:14),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF103B36), Color(0xFF0D1B22), Color(0xFF0D141F)]),
            borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFF1D5A50)),
          ),
          child: Column(children: [
            SizedBox(height: 104, child: Stack(alignment: Alignment.center, children: [
              Container(width: 82, height: 66, decoration: BoxDecoration(color: const Color(0xFF174B42), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF2A806E), width: 1.4))),
              const Icon(Icons.mark_email_unread_rounded, color: Color(0xFFB9F3E3), size: 54),
              const Positioned(right: 62, top: 8, child: Icon(Icons.stars_rounded, color: Color(0xFFF5C451), size: 26)),
              const Positioned(right: 45, bottom: 5, child: CircleAvatar(radius: 15, backgroundColor: Color(0xFFF59E0B), child: Icon(Icons.monetization_on, color: Color(0xFF17212A), size: 19))),
              const Positioned(left: 58, bottom: 7, child: Icon(Icons.auto_awesome, color: Color(0xFF6EE7C8), size: 20)),
            ])),
            const SizedBox(height: 8),
            const Text('Invite Friends and Get Coins', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text('When your friend earns their first coin, you will get $_referralBonusCoins coins.',
              textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFB8C9D2), fontSize: 12, height: 1.45)),
          ]),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFF0D141F), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF1D2F45))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('INVITATION LINK', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .8)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13), decoration: BoxDecoration(color: const Color(0xFF131E2E), borderRadius: BorderRadius.circular(10)), child: const Text(inviteUrl, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white, fontSize: 11)))),
              const SizedBox(width: 8),
              ElevatedButton.icon(onPressed: () async { await Clipboard.setData(const ClipboardData(text: inviteUrl)); if (mounted) _msg('Invitation link copied!'); },
                icon: const Icon(Icons.copy, size: 14), label: const Text('Copy'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: const Color(0xFF06251D), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13))),
            ]),
            const SizedBox(height: 12),
            Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8), decoration: BoxDecoration(color: const Color(0xFF123B35), borderRadius: BorderRadius.circular(30), border: Border.all(color: const Color(0xFF247A68))), child: const Text('Your Code: SKSAHID', style: TextStyle(color: Color(0xFF6EE7C8), fontWeight: FontWeight.w900, letterSpacing: .5)))),
          ]),
        ),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _showReferralHistory, icon: const Icon(Icons.history_rounded), label: const Text('Referral History'),
          style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF6EE7C8), side: const BorderSide(color: Color(0xFF246B5B)), padding: const EdgeInsets.symmetric(vertical: 14)))),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFF0D141F), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF1D2F45))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('Referred Players', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15))),
              Text('${_referredPlayers.length} players', style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10)),
            ]),
            const SizedBox(height: 8),
            if (_referredPlayers.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 20), child: Center(child: Text('Your invited friends will appear here.', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12))))
            else ..._referredPlayers.map((row) {
              final done = _referralCredited(row);
              final name = (row['ign'] ?? row['playerName'] ?? row['name'] ?? row['handle'] ?? 'Player').toString();
              return Container(
                margin: const EdgeInsets.only(top: 7), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(color: const Color(0xFF131E2E), borderRadius: BorderRadius.circular(11)),
                child: Row(children: [
                  const CircleAvatar(radius: 17, backgroundColor: Color(0xFF16443B), child: Icon(Icons.person, color: Color(0xFF6EE7C8), size: 18)),
                  const SizedBox(width: 9),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                    const SizedBox(height: 3),
                    Text('Joined: ${_referralDate(row['joinedAt'] ?? row['createdAt'] ?? row['timestamp'])}', style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10)),
                  ])),
                  Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5), decoration: BoxDecoration(color: (done ? const Color(0xFF10B981) : const Color(0xFFF59E0B)).withOpacity(.13), borderRadius: BorderRadius.circular(20)),
                    child: Text(done ? 'Credited +$_referralBonusCoins Coins' : 'Pending', style: TextStyle(color: done ? const Color(0xFF10B981) : const Color(0xFFF59E0B), fontSize: 9, fontWeight: FontWeight.w900))),
                ]),
              );
            }),
          ]),
        ),
        const SizedBox(height: 12),
        Text('$creditedCount friends credited • $_referralBonusCoins coins per eligible referral', style: const TextStyle(color: Color(0xFF64748B), fontSize: 10), textAlign: TextAlign.center),
      ],
    );
  }

  Widget _walletPage() {
    final creditedStatuses = {'CREDITED','APPROVED','SUCCESS','COMPLETED','REFUNDED'};
    final debitStatuses = {'DEBITED','WITHDRAWN','WITHDRAWAL'};
    int credits = 0, debits = 0, monthCredits = 0;
    final now = DateTime.now();
    final monthly = <String, int>{};
    for (final t in _txns) {
      final amount = _num(t['amt']).round();
      final status = (t['status'] ?? '').toString().toUpperCase();
      final title = (t['title'] ?? '').toString().toLowerCase();
      final isCredit = creditedStatuses.contains(status) || title.contains('reward') || title.contains('prize') || title.contains('referral') || title.contains('win') || title.contains('share') || title.contains('credit');
      final isDebit = debitStatuses.contains(status) || title.contains('entry fee') || title.contains('withdraw');
      final stamp = _historyTimestamp(t);
      if (isCredit) {
        credits += amount;
        if (stamp > 0) {
          final dt = DateTime.fromMillisecondsSinceEpoch(stamp);
          final key = '${dt.year}-${dt.month.toString().padLeft(2,'0')}';
          monthly[key] = (monthly[key] ?? 0) + amount;
          if (dt.year == now.year && dt.month == now.month) monthCredits += amount;
        }
      } else if (isDebit) { debits += amount; }
    }
    final monthKeys = monthly.keys.toList()..sort((a,b)=>b.compareTo(a));
    String monthLabel(String key) {
      final parts = key.split('-');
      final dt = DateTime(int.parse(parts[0]), int.parse(parts[1]));
      const names = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
      return '${names[dt.month-1]} ${dt.year}';
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('AVAILABLE WALLET BALANCE', style: TextStyle(color: Colors.grey, fontSize: 11)),
          Text('₹$_wallet', style: const TextStyle(fontSize: 27, fontWeight: FontWeight.bold, color: Color(0xFF10B981))),
        ]))),
        Row(children: [
          Expanded(child: ElevatedButton(onPressed: _deposit, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981)), child: const Text('Add Money', style: TextStyle(color: Colors.black)))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton(onPressed: _openWithdrawHub, child: const Text('Withdraw'))),
          const SizedBox(width: 8),
          if (!isAdmin) IconButton(tooltip: 'UPI / QR', onPressed: _deposit, icon: const Icon(Icons.qr_code_2, color: Color(0xFFF59E0B))),
          if (isSuperAdmin) IconButton(tooltip: 'Payment Settings', onPressed: _showPaymentSettingsDialog, icon: const Icon(Icons.settings, color: Color(0xFFF59E0B))),
        ]),
        if (!isSuperAdmin) Row(children: [
          Expanded(child: _walletMetric('All-time Credits', '₹$credits', Icons.trending_up, const Color(0xFF10B981))),
          const SizedBox(width: 8),
          Expanded(child: _walletMetric('This Month', '₹$monthCredits', Icons.calendar_month, const Color(0xFFF59E0B))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _walletMetric('Total Debits', '₹$debits', Icons.trending_down, Colors.redAccent)),
          const SizedBox(width: 8),
          Expanded(child: _walletMetric('Transactions', _txns.length.toString(), Icons.receipt_long, Colors.lightBlueAccent)),
        ]),
        if (!isSuperAdmin && monthKeys.isNotEmpty) ...[
          const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.only(top: 14,bottom: 5), child: Text('MONTH-WISE EARNINGS', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFF59E0B))))),
          SizedBox(height: 64, child: ListView(scrollDirection: Axis.horizontal, children: monthKeys.map((k)=>Container(width: 126, margin: const EdgeInsets.only(right: 8), child: Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(mainAxisAlignment: MainAxisAlignment.center,crossAxisAlignment: CrossAxisAlignment.start,children:[Text(monthLabel(k),style: const TextStyle(fontSize: 12,color: Colors.grey)),const SizedBox(height: 4),Text('₹${monthly[k]}',style: const TextStyle(fontWeight: FontWeight.bold,color: Color(0xFF10B981),fontSize: 17))]))))).toList())),
        ],
        const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.only(top: 12,bottom: 6), child: Text('ALL TRANSACTION HISTORY', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFF59E0B))))),
        Expanded(child: _txns.isEmpty ? const Center(child: Text('Abhi koi wallet transaction nahi hai.')) : ListView.builder(itemCount: _txns.length,itemBuilder: (_,i)=>ListTile(leading: const Icon(Icons.receipt_long,color: Color(0xFFF59E0B)),title: Text('${_txns[i]['title'] ?? 'Wallet Transaction'}'),subtitle: Text('${_txns[i]['sub'] ?? ''} • ${_txns[i]['status'] ?? ''}\n${_formatHistoryDateTime(_txns[i])}'),trailing: Text('₹${_txns[i]['amt'] ?? 0}')))),
      ]),
    );
  }

  Widget _walletMetric(String title, String value, IconData icon, Color color) {
    return Card(child: Padding(padding: const EdgeInsets.all(10), child: Row(children: [
      Icon(icon,color:color,size:20), const SizedBox(width:8),
      Expanded(child: Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:const TextStyle(fontSize:10,color:Colors.grey),maxLines:1,overflow:TextOverflow.ellipsis),
        Text(value,style:TextStyle(fontSize:17,fontWeight:FontWeight.bold,color:color)),
      ])),
    ])));
  }

  Future<void> _showFinanceDashboard() async {
    if (!isSuperAdmin || !mounted) return;
    var tab = 0;
    var loading = false;
    var hasLoaded = false;
    String? loadError;
    StateSetter? refreshFinance;
    final accounts = <Map>[];
    final deposits = <Map>[];
    final withdrawals = <Map>[];
    DateTime? lastFinanceRefresh;
    Future<void> reloadFinance() async {
      if (loading) return;
      loading = true;
      loadError = null;
      refreshFinance?.call(() {});
      try {
        // Core Finance data is independent from optional history nodes.
        // A denied/empty deposits or transaction request must not block the dashboard.
        final core = await Future.wait<http.Response>([
          http.get(Uri.parse('$kDbUrl/matches.json?auth=${widget.token}')).timeout(const Duration(seconds: 15)),
          http.get(Uri.parse('$kDbUrl/match_hisaab.json?auth=${widget.token}')).timeout(const Duration(seconds: 15)),
        ]);
        for (var i = 0; i < core.length; i++) {
          if (core[i].statusCode != 200) {
            throw Exception('Finance data read failed (HTTP ${core[i].statusCode}, request ${i + 1})');
          }
        }
        final liveMatches = <Map<String,dynamic>>[];
        if (core[0].body.trim() != 'null') {
          final rawMatches = jsonDecode(core[0].body);
          if (rawMatches is Map) {
            rawMatches.forEach((id, value) {
              if (value is Map) liveMatches.add({...Map<String,dynamic>.from(value), 'id':id.toString()});
            });
          }
        }
        final rawHisaab = core[1].body.trim() == 'null'
            ? <String,dynamic>{}
            : (jsonDecode(core[1].body) as Map).map((k,v) => MapEntry(k.toString(),v));
        final freshAccounts = <Map>[];
        for (final m in liveMatches) {
          final id = m['id'].toString();
          final saved = rawHisaab[id] is Map
              ? Map<String,dynamic>.from(rawHisaab[id] as Map)
              : <String,dynamic>{};
          final h = <String,dynamic>{
            'id':id,
            'title':saved['title'] ?? m['title'] ?? 'Match',
            'collection':_rosterCollection(m, saved),
            'prizeSent':saved['prizeSent'] ?? 0,
            'expenses':saved['expenses'] ?? <String,dynamic>{},
            'adminPayments':saved['adminPayments'] ?? <String,dynamic>{},
            ...saved,
          };
          freshAccounts.add({
            'id':id,
            'title':m['title'] ?? h['title'] ?? 'Match',
            'match':m,
            ...h,
            'collection':_rosterCollection(m, h),
          });
        }
        rawHisaab.forEach((id, value) {
          if (value is Map && !freshAccounts.any((a) => a['id'].toString() == id.toString())) {
            freshAccounts.add({
              'id':id.toString(),
              ...Map<String,dynamic>.from(value),
              'match':<String,dynamic>{'id':id.toString(),'title':value['title'] ?? 'Match','players':<String,dynamic>{}},
            });
          }
        });
        accounts
          ..clear()
          ..addAll(freshAccounts);

        // Optional supporting lists: update each when permitted, without
        // preventing the core match/profit dashboard from refreshing.
        Future<void> loadOptional(String path, List<Map> target) async {
          try {
            final response = await http.get(Uri.parse('$kDbUrl/$path.json?auth=${widget.token}')).timeout(const Duration(seconds: 10));
            if (response.statusCode != 200) return;
            final next = <Map>[];
            if (response.body.trim() != 'null') {
              final data = jsonDecode(response.body);
              if (data is Map) data.forEach((k,v) { if (v is Map) next.add({'id':k.toString(), ...Map<String,dynamic>.from(v)}); });
            }
            target
              ..clear()
              ..addAll(next);
          } catch (_) {}
        }
        await Future.wait([
          loadOptional('deposits', deposits),
          loadOptional('withdrawals', withdrawals),
        ]);
        try {
          final txResponse = await http.get(Uri.parse('$kDbUrl/users/${widget.uid}/txns.json?auth=${widget.token}')).timeout(const Duration(seconds: 10));
          if (txResponse.statusCode == 200) {
            final txBody = txResponse.body.trim();
            if (txBody == 'null') {
              _txns = [];
            } else {
              final txData = jsonDecode(txBody);
              if (txData is Map) {
                _txns = txData.entries.where((e) => e.value is Map)
                  .map((e) => <String,dynamic>{'id':e.key.toString(), ...Map<String,dynamic>.from(e.value as Map)})
                  .toList()
                  ..sort((a,b) => _historyTimestamp(b).compareTo(_historyTimestamp(a)));
              }
            }
          }
        } catch (_) {}
        lastFinanceRefresh = DateTime.now();
      } catch (e) {
        loadError = e.toString().replaceAll('Exception: ', '');
      } finally {
        loading = false;
        hasLoaded = true;
        refreshFinance?.call(() {});
      }
    }
    Future<void> showFinanceHisaab(BuildContext pageContext, Map account) async {
      final data = Map<String,dynamic>.from(account);
      final match = account['match'] is Map
          ? Map<String,dynamic>.from(account['match'] as Map)
          : <String,dynamic>{'id':account['id'],'title':account['title'],'players':<String,dynamic>{}};
      final id = (account['id'] ?? '').toString();
      final title = (account['title'] ?? 'Match').toString();
      bool transferring = false;
      await showDialog<void>(
        context: pageContext,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final collection = _num(data['collection']);
            final prize = _num(data['prizeSent']);
            final expenses = _matchExpenses(data);
            final netProfit = collection - prize - expenses;
            final skShare = netProfit > 0 ? (netProfit * 0.75).round() : 0;
            final alreadyTransferred = _num(data['transferredAmount']);
            final available = skShare - alreadyTransferred;
            return AlertDialog(
              title: Text('₹ Hisaab • $title', style: const TextStyle(fontSize: 16)),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                _hisaabRow('Total Collection', collection, const Color(0xFF10B981)),
                _hisaabRow('Prize Sent', prize, const Color(0xFFF59E0B)),
                _hisaabRow('Match Expenses', expenses, Colors.redAccent),
                const Divider(),
                _hisaabRow('Net Profit', netProfit, netProfit >= 0 ? const Color(0xFF10B981) : Colors.redAccent),
                _hisaabRow('Admins Pool • 25%', netProfit > 0 ? (netProfit * 0.25).round() : 0, Colors.amber),
                _hisaabRow('SK eSports Share • 75%', skShare, const Color(0xFF10B981)),
                if (alreadyTransferred > 0) _hisaabRow('Already Transferred', alreadyTransferred, Colors.lightBlueAccent),
                if (available > 0 && alreadyTransferred > 0) _hisaabRow('Available to Transfer', available, const Color(0xFF10B981)),
                if (isSuperAdmin && available > 0) ...[
                  const SizedBox(height: 12),
                  SizedBox(width: double.infinity, child: ElevatedButton.icon(
                    onPressed: transferring ? null : () async {
                      setDialogState(() => transferring = true);
                      await _transferMatchProfit({'id':id,'title':title,'match':match});
                      try {
                        final latest = await _readMatchHisaab(id,title);
                        if (dialogContext.mounted) setDialogState(() { data..clear()..addAll(latest); transferring = false; });
                      } catch (_) {
                        if (dialogContext.mounted) setDialogState(() => transferring = false);
                      }
                    },
                    icon: transferring ? const Icon(Icons.hourglass_top) : const Icon(Icons.account_balance_wallet),
                    label: const Text('Transfer Profit to Main Wallet'),
                  )),
                ],
              ]),
              actions: [
                if (isSuperAdmin)
                  TextButton.icon(
                    onPressed: () async {
                      Navigator.pop(dialogContext);
                      final saved = await _addMatchExpense(match);
                      if (saved && pageContext.mounted) {
                        try {
                          final latest = await _readMatchHisaab(id, title);
                          await showFinanceHisaab(pageContext, <String,dynamic>{...account, ...latest, 'id': id, 'title': title, 'match': match});
                        } catch (e) {
                          _msg('Expense saved, but Hisaab refresh failed: ${e.toString()}');
                        }
                      }
                    },
                    icon: const Icon(Icons.add_circle_outline),
                    label: const Text('Add Expense'),
                  ),
                TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
              ],
            );
          },
        ),
      );
    }
    final routeFuture = Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(
            title: const Text('SK eSports Finance', style: TextStyle(color: Color(0xFFF59E0B))),
            backgroundColor: const Color(0xFF0D141F),
            actions: [
              IconButton(
                tooltip: 'Refresh Finance',
                // Keep this as a permanent refresh icon. The Finance body has
                // its own state builder; an AppBar spinner can otherwise stay
                // visible because that nested builder does not rebuild AppBar.
                onPressed: () { reloadFinance(); },
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: StatefulBuilder(
            builder: (ctx, setD) {
              refreshFinance = setD;
              if (loading && !hasLoaded) return Center(child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.account_balance_wallet_outlined, size: 42, color: Color(0xFFF59E0B)),
                  const SizedBox(height: 12),
                  const Text('Finance data load ho raha hai. Upar Refresh dabakar dobara try karein.', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(onPressed: reloadFinance, icon: const Icon(Icons.refresh), label: const Text('Refresh Finance')),
                ]),
              ));
              if (loadError != null && accounts.isEmpty) {
                return Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.error_outline, color: Colors.orange, size: 36),
                    const SizedBox(height: 12),
                    Text('Finance load failed: $loadError', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    ElevatedButton(onPressed: loading ? null : reloadFinance, child: const Text('Retry')),
                  ]),
                ));
              }
              int allTimeCredits = 0, thisMonthCredits = 0;
              final financeMonthly = <String,int>{};
              final financeNow = DateTime.now();
              const financeCreditStatuses = {'CREDITED','APPROVED','SUCCESS','COMPLETED'};
              const financeDebitStatuses = {'DEBITED','WITHDRAWN','WITHDRAWAL'};
              for (final t in _txns) {
                final amount = _num(t['amt']).round();
                final status = (t['status'] ?? '').toString().toUpperCase();
                final title = (t['title'] ?? '').toString().toLowerCase();
                final credit = financeCreditStatuses.contains(status) || title.contains('reward') || title.contains('prize') || title.contains('referral') || title.contains('win') || title.contains('share') || title.contains('credit');
                final debit = financeDebitStatuses.contains(status) || title.contains('entry fee') || title.contains('withdraw');
                if (!credit || debit) continue;
                allTimeCredits += amount;
                final stamp = _historyTimestamp(t);
                if (stamp > 0) {
                  final dt = DateTime.fromMillisecondsSinceEpoch(stamp);
                  final key = '${dt.year}-${dt.month.toString().padLeft(2,'0')}';
                  financeMonthly[key] = (financeMonthly[key] ?? 0) + amount;
                  if (dt.year == financeNow.year && dt.month == financeNow.month) thisMonthCredits += amount;
                }
              }
              final financeMonthKeys = financeMonthly.keys.toList()..sort((a,b)=>b.compareTo(a));
              String financeMonthLabel(String key) {
                final parts = key.split('-');
                final dt = DateTime(int.parse(parts[0]), int.parse(parts[1]));
                const names = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
                return '${names[dt.month-1]} ${dt.year}';
              }
              final collection = accounts.fold<int>(0, (n, a) => n + _num(a['collection']));
          final prizes = accounts.fold<int>(0, (n, a) => n + _num(a['prizeSent']));
          final expenses = accounts.fold<int>(0, (n, a) => n + _matchExpenses(a));
          final net = collection - prizes - expenses;
          final players = <Map<String, dynamic>>[];
          for (final a in accounts) {
            final m = a['match'] as Map;
            final roster = m['players'] is Map ? m['players'] as Map : <dynamic, dynamic>{};
            for (final e in roster.entries) {
              final p = e.value is Map ? Map<String, dynamic>.from(e.value as Map) : <String, dynamic>{};
              players.add({'match': a['title'], ...p});
            }
          }
          Widget metric(String label, String value, IconData icon, {bool highlight = false}) {
            return SizedBox(
              width: (MediaQuery.of(ctx).size.width - 42) / 2,
              child: Card(
                elevation: 0,
                color: highlight ? const Color(0xFF24202A) : const Color(0xFF1B1B24),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: highlight ? const Color(0xFF00D68F).withOpacity(.30) : Colors.white.withOpacity(.06)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(icon, size: 20, color: highlight ? const Color(0xFF00D68F) : const Color(0xFFFFA21A)),
                    const SizedBox(height: 12),
                    Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: highlight ? const Color(0xFF00D68F) : Colors.white)),
                    const SizedBox(height: 4),
                    Text(label, maxLines: 2, style: const TextStyle(fontSize: 12, color: Colors.white60)),
                  ]),
                ),
              ),
            );
          }
          Widget page;
          if (tab == 0) {
            page = ListView(padding: const EdgeInsets.fromLTRB(12, 14, 12, 24), children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF292333), Color(0xFF1B1B24)]),
                  border: Border.all(color: const Color(0xFFFFA21A).withOpacity(.22)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('EARNINGS SUMMARY', style: TextStyle(fontSize: 11, letterSpacing: 1.4, color: Colors.white60, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text('₹${allTimeCredits}', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: Color(0xFF00D68F))),
                  const Text('Total earning • All time', style: TextStyle(color: Colors.white70, fontSize: 13)),
                  const SizedBox(height: 16),
                  Container(height: 1, color: Colors.white12),
                  const SizedBox(height: 13),
                  Row(children: [
                    const Icon(Icons.calendar_month_rounded, color: Color(0xFFFFA21A), size: 19),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('This month', style: TextStyle(color: Colors.white70))),
                    Text('₹${thisMonthCredits}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19, color: Colors.white)),
                  ]),
                ]),
              ),
              if (financeMonthKeys.isNotEmpty) ...[
                const Padding(padding: EdgeInsets.fromLTRB(4, 22, 4, 10), child: Text('MONTHLY EARNINGS', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: .8, color: Color(0xFFFFA21A)))),
                SizedBox(height: 94, child: ListView(scrollDirection: Axis.horizontal, children: financeMonthKeys.map((k) => Container(
                  width: 148,
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: const Color(0xFF1B1B24), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(financeMonthLabel(k), style: const TextStyle(fontSize: 12, color: Colors.white60)),
                    const SizedBox(height: 7),
                    Text('₹${financeMonthly[k]}', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF00D68F), fontSize: 20)),
                  ]),
                )).toList())),
              ],
              const Padding(padding: EdgeInsets.fromLTRB(4, 22, 4, 10), child: Text('MATCH FINANCIALS', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: .8, color: Color(0xFFFFA21A)))),
              Wrap(spacing: 10, runSpacing: 10, children: [
                metric('Total collection', '₹${collection}', Icons.payments_outlined),
                metric('Player prizes', '₹${prizes}', Icons.emoji_events_outlined),
                metric('Match expenses', '₹${expenses}', Icons.receipt_long_outlined),
                metric('Net profit', '₹${net}', Icons.trending_up_rounded, highlight: true),
              ]),
              const Padding(padding: EdgeInsets.fromLTRB(4, 22, 4, 10), child: Text('PROFIT DISTRIBUTION', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: .8, color: Color(0xFFFFA21A)))),
              Row(children: [
                Expanded(child: metric('Admins pool • 25%', '₹${(net > 0 ? net * .25 : 0).toStringAsFixed(2)}', Icons.groups_2_outlined)),
                const SizedBox(width: 10),
                Expanded(child: metric('SK eSports • 75%', '₹${(net > 0 ? net * .75 : 0).toStringAsFixed(2)}', Icons.workspace_premium_outlined, highlight: true)),
              ]),
              if (loadError != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text('Refresh warning: $loadError', style: const TextStyle(color: Colors.orangeAccent, fontSize: 12))),
            ]);
          } else if (tab == 1) {
            final widgets = <Widget>[];
            for (final a in accounts) {
              final m = a['match'] as Map;
              final profit = _num(a['collection']) - _num(a['prizeSent']) - _matchExpenses(a);
              final total = _matchIndividualPlayerCount(m);
              final paid = a['adminPayments'] is Map ? a['adminPayments'] as Map : <dynamic, dynamic>{};
              final rows = _adminLeaderboardRows(m);
              final adminWidgets = <Widget>[];
              for (final r in rows) {
                final count = _num(r['count']);
                final amount = profit > 0 ? (profit * .25 * count / (total == 0 ? 1 : total)).round() : 0;
                final status = paid[r['uid']] is Map ? paid[r['uid']]['status'] : 'PENDING';
                adminWidgets.add(ListTile(
                  dense: true,
                  title: Text(r['name'].toString() + ' • ' + count.toString() + ' players'),
                  subtitle: Text((total == 0 ? 0 : 25 * count / total).toStringAsFixed(2) + '% of Net Profit • ₹' + amount.toString() + ' • ' + status.toString()),
                  trailing: status == 'PAID' ? const Text('PAID') : TextButton(onPressed: () => _payAdminShare(m, Map<String, dynamic>.from(r)), child: const Text('Add to Wallet')),
                ));
              }
              widgets.add(Card(child: Column(children: [
                ListTile(
                  title: Text(a['title'].toString()),
                  subtitle: Text('Collection ₹' + a['collection'].toString() + ' • Net ₹' + profit.toString()),
                  trailing: isSuperAdmin ? IconButton(
                    tooltip: 'Delete Match',
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    onPressed: () => _deleteFinanceMatch(a),
                  ) : null,
                ),
                ...adminWidgets,
                if (isSuperAdmin)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: () => _configureMatchVotingAdmins(m),
                        icon: const Icon(Icons.how_to_vote),
                        label: Text(m['adminSelectionEnabled'] == true ? 'MANAGE VOTING ADMINS' : 'ADD ADMINS FOR THIS MATCH'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFF59E0B),
                          foregroundColor: Colors.black,
                          minimumSize: const Size.fromHeight(46),
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(onPressed: () { Navigator.pop(ctx); _showAdminSelectionLeaderboard(m); }, icon: const Icon(Icons.poll, size: 16), label: const Text('Admin Picks')),

                      OutlinedButton.icon(
                        onPressed: () => showFinanceHisaab(ctx, a),
                        icon: const Icon(Icons.receipt_long, size: 16),
                        label: const Text('Hisaab'),
                      ),
                    ],
                  ),
                ),
              ])));
            }
            page = ListView(children: widgets);
          } else if (tab == 2) {
            final widgets = <Widget>[];
            for (final p in players) {
              final members = p['members'] is List ? p['members'] as List : [p];
              final ids = members.whereType<Map>().map((x) => (x['bgmiId'] ?? '').toString()).where((x) => x.isNotEmpty).toList();
              widgets.add(ListTile(
                title: Text((p['ign'] ?? 'Player').toString() + ' • ' + p['match'].toString()),
                subtitle: Text('Admin: ' + (p['selectedAdminName'] ?? '-').toString() + ' • Kills: ' + (p['kills'] ?? 0).toString() + ' • Entry: ₹' + (p['feePaid'] ?? 0).toString() + ' • Reward: ₹' + (p['reward'] ?? 0).toString() + '\n' + (ids.toSet().length != ids.length ? 'Duplicate ID' : 'ID OK') + ' • ' + (p['refundStatus'] ?? 'No refund').toString()),
              ));
            }
            page = ListView(children: widgets);
          } else {
            final widgets = <Widget>[const ListTile(title: Text('Admin Share Payments'))];
            for (final a in accounts) {
              if (a['adminPayments'] is Map) {
                for (final payment in (a['adminPayments'] as Map).values.whereType<Map>()) {
                  widgets.add(ListTile(title: Text((payment['name'] ?? 'Admin').toString() + ' • ' + a['title'].toString()), subtitle: Text((payment['status'] ?? 'PENDING').toString() + ' • UTR / Proof: ' + (payment['utr'] ?? payment['proof'] ?? 'Wallet credit').toString()), trailing: Text('₹' + (payment['amount'] ?? 0).toString())));
                }
              }
            }
            widgets.add(const Divider());
            widgets.add(const ListTile(title: Text('Deposits / Withdrawals • UTR / Proof')));
            for (final p in deposits) {
              widgets.add(ListTile(dense: true, title: Text('Deposit • ' + (p['status'] ?? 'PENDING').toString() + ' • ₹' + (p['amt'] ?? p['amount'] ?? 0).toString()), subtitle: Text('UTR: ' + (p['utr'] ?? '-').toString() + ' • Proof: ' + (p['proof'] ?? p['screenshot'] ?? '-').toString())));
            }
            for (final p in withdrawals) {
              widgets.add(ListTile(dense: true, title: Text('Withdrawal • ' + (p['status'] ?? 'PENDING').toString() + ' • ₹' + (p['amt'] ?? 0).toString()), subtitle: Text('UTR: ' + (p['utr'] ?? '-').toString())));
            }
            page = ListView(children: widgets);
          }
          return Column(children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              color: const Color(0xFF11151D),
              child: Row(children: [
                const Icon(Icons.verified_outlined, size: 15, color: Color(0xFF00D68F)),
                const SizedBox(width: 7),
                Expanded(child: Text(
                  lastFinanceRefresh == null
                      ? (loading ? 'Updating Finance data…' : 'Finance overview')
                      : 'Updated ${TimeOfDay.fromDateTime(lastFinanceRefresh!).format(ctx)}',
                  style: const TextStyle(fontSize: 12, color: Colors.white60),
                )),
                if (loadError != null) const Icon(Icons.warning_amber_rounded, size: 16, color: Colors.orangeAccent),
              ]),
            ),
            SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
              for (var i = 0; i < 4; i++) Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(['Overview', 'Match Manager', 'All Players', 'Payments'][i]), selected: tab == i, onSelected: (_) => setD(() => tab = i))),
            ])),
            Expanded(child: page),
          ]);
        },
      ),
      ),
      ),
    );
    reloadFinance();
    await routeFuture;
  }


  Future _saveTxn(String uid, int bal, String title, String sub, int amt, String status) async {
    final now = DateTime.now();
    final dt = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final t = {
      'title': title,
      'sub': '$sub • $dt',
      'amt': amt,
      'status': status,
      'time': dt,
      'createdAt': now.millisecondsSinceEpoch,
    };
    final txnId = now.microsecondsSinceEpoch.toString();
    final patch = <String, dynamic>{
      'users/$uid/wallet': bal,
      'users/$uid/txns/$txnId': t,
    };
    final res = await http.patch(Uri.parse('$kDbUrl/.json?auth=${widget.token}'), body: jsonEncode(patch));
    if (res.statusCode < 200 || res.statusCode >= 300) throw Exception('Wallet/transaction atomic update failed (${res.statusCode}). Firebase Rules check karein.');
    if (uid == widget.uid && mounted) setState(() { _wallet = bal; _txns.insert(0, {'id': txnId, ...t}); });
  }


  String _dateTimeInput(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  Future<void> _pickDateTime(TextEditingController c) async {
    final now = DateTime.now();
    final seed = DateTime.tryParse(c.text.trim().replaceFirst(' ', 'T')) ?? now.add(const Duration(hours: 1));
    final date = await showDatePicker(context: context, initialDate: seed, firstDate: DateTime(now.year, now.month, now.day), lastDate: DateTime(now.year + 5));
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(seed));
    if (time == null || !mounted) return;
    c.text = _dateTimeInput(DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }
  String _smartMatchTime(Map m) {
    final ms = _num(m['startAt']);
    if (ms <= 0) return (m['time'] ?? 'Not set').toString();
    final d = DateTime.fromMillisecondsSinceEpoch(ms), now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day), date = DateTime(d.year, d.month, d.day);
    final diff = date.difference(today).inDays;
    const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    const weekdays = ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
    final day = diff == 0 ? 'Today' : (diff == 1 ? 'Tomorrow' : '${weekdays[d.weekday - 1]}, ${d.day}');
    String clock(DateTime value) {
      final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
      return '${hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')} ${value.hour >= 12 ? 'PM' : 'AM'}';
    }
    return '$day, ${d.day} ${months[d.month - 1]} • Start ${clock(d)}';
  }

  bool _matchClosed(Map m) { final c = _num(m['closeAt']); return m['status'] == 'CLOSED' || (c > 0 && _clock.millisecondsSinceEpoch >= c); }
  bool _isMatchCompleted(Map m) => m['status'] == 'COMPLETED' || m['completed'] == true;
  int _roomReleaseTime(Map m) {
    final start = _num(m['startAt']);
    if (start > 0) return start - const Duration(minutes: 15).inMilliseconds;
    return _num(m['roomReleaseAt']);
  }
  bool _roomAvailable(Map m) {
    // Credentials saved by Admin/Co-Admin are visible immediately.
    // Match start time and the old 15-minute release timestamp do not hide them.
    return (m['rId'] ?? '').toString().trim().isNotEmpty &&
        (m['rPass'] ?? '').toString().trim().isNotEmpty;
  }
  String _timeLabel(dynamic raw) { final ms = _num(raw); if (ms <= 0) return 'Not set'; final d = DateTime.fromMillisecondsSinceEpoch(ms); return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}'; }

  void _editMatchTiming(Map m) {
    final currentStartMs = _num(m['startAt']) > 0
        ? _num(m['startAt'])
        : DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
    final startC = TextEditingController(
      text: _dateTimeInput(DateTime.fromMillisecondsSinceEpoch(currentStartMs)),
    );
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Edit Match Start Time'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: startC,
          readOnly: true,
          onTap: () => _pickDateTime(startC),
          decoration: const InputDecoration(
            labelText: 'New Match Start Date & Time',
            suffixIcon: Icon(Icons.event_available),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Start time badalne par registration close time bhi usi ke saath aage/peeche hoga. Room ID release match se 15 minute pehle rahega.',
          style: TextStyle(fontSize: 11, color: Colors.amber),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(onPressed: () async {
          final start = DateTime.tryParse(startC.text.trim().replaceFirst(' ', 'T'));
          if (start == null) return _msg('Valid match start date/time select karein.');
          final startMs = start.millisecondsSinceEpoch;
          final data = {
            'startAt': startMs,
            'closeAt': startMs,
            'roomReleaseAt': startMs - const Duration(minutes: 15).inMilliseconds,
            'time': _smartMatchTime({'startAt': startMs}),
          };
          final res = await http.patch(
            Uri.parse('$kDbUrl/matches/${m['id']}.json?auth=${widget.token}'),
            body: jsonEncode(data),
          );
          if (res.statusCode >= 200 && res.statusCode < 300) {
            m.addAll(data);
            if (mounted) setState(() => _sortMatches());
            Navigator.pop(ctx);
            _msg('Match start time aur registration close time update ho gaye.');
          } else {
            _msg('Start time save nahi hua (HTTP ${res.statusCode}). Firebase rules check karein.');
          }
        }, child: const Text('Save Start Time')),
      ],
    ));
  }
  Future<void> _toggleMatchHold(Map m) async {
    final hold = m['hold'] != true;
    final res = await http.patch(Uri.parse('$kDbUrl/matches/${m['id']}.json?auth=${widget.token}'), body: jsonEncode({'hold': hold}));
    if (res.statusCode >= 200 && res.statusCode < 300) { setState(() => m['hold'] = hold); _msg(hold ? 'Match HOLD par hai; room release ruk gaya.' : 'Match resume kar diya.'); } else { _msg('Hold status save nahi hua.'); }
  }
  void _showPendingDepositsDialog() {
    if (!_can('deposits_view')) return _msg('Deposits dekhne ki permission nahi hai.');
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: Text('Pending UTR Deposits (${_deps.length})', style: const TextStyle(fontSize: 15)),
      content: SizedBox(width: double.maxFinite, height: 350, child: _deps.isEmpty ? const Center(child: Text('Koi pending deposit nahi hai')) : ListView.builder(itemCount: _deps.length, itemBuilder: (_, i) {
        final d = _deps[i];
        return Card(child: ListTile(title: Text('${d['ign']} • ₹${d['amt']}'), subtitle: Text('UTR: ${d['utr']}'), trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (isSuperAdmin) IconButton(icon: const Icon(Icons.check_circle, color: Color(0xFF10B981)), onPressed: () async {
            final uid = d['uid'].toString();
            final depositCheck = await http.get(Uri.parse('$kDbUrl/deposits/${d['id']}.json?auth=${widget.token}'));
            if (depositCheck.statusCode != 200 || depositCheck.body.trim() == 'null') return _msg('Deposit record verify nahi hua; approval roki gayi.');
            final liveDeposit = jsonDecode(depositCheck.body);
            if (liveDeposit is! Map || (liveDeposit['status'] ?? '').toString() != 'PENDING') return _msg('Ye deposit pehle hi process ho chuka hai.');
            final userCheck = await http.get(Uri.parse('$kDbUrl/users/$uid.json?auth=${widget.token}'));
            if (userCheck.statusCode != 200 || userCheck.body.trim() == 'null') return _msg('Player wallet record nahi mila.');
            final u = jsonDecode(userCheck.body) as Map;
            final amt = _num(liveDeposit['amt']);
            if (amt <= 0) return _msg('Deposit amount invalid hai.');
            Navigator.pop(ctx);
            final txnId = (d['id'] ?? DateTime.now().microsecondsSinceEpoch.toString()).toString();
            final now = DateTime.now();
            final dt = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
            final patch = <String, dynamic>{
              'users/$uid/wallet': _num(u['wallet']) + amt,
              'users/$uid/txns/$txnId': {'title': 'Wallet Deposit', 'sub': 'UTR: ${d['utr']} • $dt', 'amt': amt, 'status': 'APPROVED', 'time': dt, 'createdAt': now.millisecondsSinceEpoch},
              'deposits/${d['id']}/status': 'APPROVED',
              'deposits/${d['id']}/approvedAt': DateTime.now().millisecondsSinceEpoch,
            };
            final res = await http.patch(Uri.parse('$kDbUrl/.json?auth=${widget.token}'), body: jsonEncode(patch));
            if (res.statusCode < 200 || res.statusCode >= 300) return _msg('Deposit approval fail hui. Firebase Rules check karein.');
            _msg('Approved!'); _sync();
          }),
          if (isSuperAdmin) IconButton(icon: const Icon(Icons.cancel, color: Colors.redAccent), onPressed: () async { Navigator.pop(ctx); await http.patch(Uri.parse('$kDbUrl/deposits/${d['id']}.json?auth=${widget.token}'), body: jsonEncode({'status': 'REJECTED'})); _sync(); }),
        ])));
      })),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ));
  }

  void _showPendingWithdrawalsDialog() {
    if (!_can('withdrawals_view')) return _msg('Withdrawals dekhne ki permission nahi hai.');
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: Text('Pending Withdrawals (${_withs.length})', style: const TextStyle(fontSize: 15)),
      content: SizedBox(width: double.maxFinite, height: 390, child: _withs.isEmpty ? const Center(child: Text('Koi pending withdrawal nahi hai')) : ListView.builder(itemCount: _withs.length, itemBuilder: (_, i) {
        final wd = _withs[i];
        return Card(child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${wd['ign']} • ₹${wd['amt']}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 3),
            SelectableText('UPI: ${wd['upi']}'),
            const SizedBox(height: 6),
            Wrap(spacing: 4, children: [
              TextButton.icon(
                onPressed: () { Clipboard.setData(ClipboardData(text: '${wd['upi']}')); _msg('Player UPI Copied!'); },
                icon: const Icon(Icons.copy, color: Colors.lightBlueAccent, size: 18),
                label: const Text('Copy UPI'),
              ),
              if (isSuperAdmin) TextButton.icon(
                onPressed: () async {
                  final uid = (wd['uid'] ?? '').toString();
                  final id = (wd['id'] ?? '').toString();
                  final amt = _num(wd['amt']);
                  if (uid.isEmpty || id.isEmpty || amt <= 0) return _msg('Withdrawal record incomplete hai.');
                  final txnId = (wd['txnId'] ?? id).toString();
                  final now = DateTime.now();
                  final dt = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                  final patch = <String, dynamic>{
                    'withdrawals/$id/status': 'SUCCESS',
                    'withdrawals/$id/approvedAt': now.millisecondsSinceEpoch,
                    'withdrawals/$id/processedBy': widget.uid,
                    'users/$uid/txns/$txnId/status': 'WITHDRAWN',
                    'users/$uid/txns/$txnId/title': 'UPI Withdrawal',
                    'users/$uid/txns/$txnId/sub': '${wd['upi']} • $dt',
                  };
                  // Old requests were not debited on submission; debit those once on approval.
                  if (wd['walletDebited'] != true) {
                    final walletRes = await http.get(Uri.parse('$kDbUrl/users/$uid/wallet.json?auth=${widget.token}'));
                    if (walletRes.statusCode != 200) return _msg('Player wallet read nahi hua; approval nahi ki.');
                    final balance = _num(jsonDecode(walletRes.body));
                    if (balance < amt) return _msg('Player wallet balance insufficient hai.');
                    patch['users/$uid/wallet'] = balance - amt;
                    patch['users/$uid/txns/$txnId'] = {
                      'title': 'UPI Withdrawal', 'sub': '${wd['upi']} • $dt',
                      'amt': amt, 'status': 'WITHDRAWN', 'time': dt,
                      'createdAt': now.millisecondsSinceEpoch,
                    };
                  }
                  final res = await http.patch(Uri.parse('$kDbUrl/.json?auth=${widget.token}'), body: jsonEncode(patch));
                  if (res.statusCode < 200 || res.statusCode >= 300) return _msg('Approval fail hui (HTTP ${res.statusCode}).');
                  if (ctx.mounted) Navigator.pop(ctx);
                  _msg('Payment Successful! ₹$amt withdrawal paid/approved. Wallet se dobara deduction nahi hui.');
                  await _sync();
                },
                icon: const Icon(Icons.check_circle, color: Color(0xFF10B981), size: 18),
                label: const Text('Approve'),
              ),
              if (isSuperAdmin) TextButton.icon(
                onPressed: () async {
                  final uid = (wd['uid'] ?? '').toString();
                  final id = (wd['id'] ?? '').toString();
                  final amt = _num(wd['amt']);
                  if (uid.isEmpty || id.isEmpty || amt <= 0) return _msg('Withdrawal record incomplete hai.');
                  final confirm = await showDialog<bool>(
                    context: ctx,
                    builder: (confirmCtx) => AlertDialog(
                      title: const Text('Reject Withdrawal?'),
                      content: Text('₹$amt player ke Main Wallet mein refund karna hai?'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(confirmCtx, false), child: const Text('Cancel')),
                        ElevatedButton(onPressed: () => Navigator.pop(confirmCtx, true), child: const Text('Reject & Refund')),
                      ],
                    ),
                  );
                  if (confirm != true) return;
                  final now = DateTime.now();
                  final refundTxnId = 'refund_$id';
                  final patch = <String, dynamic>{
                    'withdrawals/$id/status': 'REJECTED',
                    'withdrawals/$id/rejectedAt': now.millisecondsSinceEpoch,
                    'withdrawals/$id/processedBy': widget.uid,
                  };
                  if (wd['walletDebited'] == true) {
                    final walletRes = await http.get(Uri.parse('$kDbUrl/users/$uid/wallet.json?auth=${widget.token}'));
                    if (walletRes.statusCode != 200) return _msg('Player wallet read nahi hua; refund nahi kiya.');
                    final balance = _num(jsonDecode(walletRes.body));
                    patch['users/$uid/wallet'] = balance + amt;
                    patch['users/$uid/txns/$refundTxnId'] = {
                      'title': 'Withdrawal Refund',
                      'sub': 'Rejected withdrawal • ${wd['upi']}',
                      'amt': amt,
                      'status': 'REFUNDED',
                      'createdAt': now.millisecondsSinceEpoch,
                    };
                  }
                  final res = await http.patch(Uri.parse('$kDbUrl/.json?auth=${widget.token}'), body: jsonEncode(patch));
                  if (res.statusCode < 200 || res.statusCode >= 300) return _msg('Reject/refund fail hui (HTTP ${res.statusCode}).');
                  if (ctx.mounted) Navigator.pop(ctx);
                  _msg(wd['walletDebited'] == true ? 'Withdrawal rejected; ₹$amt Main Wallet mein refund ho gaye.' : 'Old request rejected; pehle deduction nahi hui thi, isliye refund nahi chahiye tha.');
                  await _sync();
                },
                icon: const Icon(Icons.cancel, color: Colors.redAccent, size: 18),
                label: const Text('Reject'),
              ),
            ]),
          ]),
        ));
      })),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ));
  }

  Future<void> _markMatchCompleted(Map m) async {
    if (!isAdmin || _isMatchCompleted(m)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mark Match Completed?'),
        content: Text('${m['title'] ?? 'Match'} ko completed mark karna hai?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Mark Completed')),
        ],
      ),
    );
    if (confirmed != true) return;
    final res = await http.patch(
      Uri.parse('$kDbUrl/matches/${m['id']}.json?auth=${widget.token}'),
      body: jsonEncode({'status': 'COMPLETED', 'completed': true, 'completedAt': DateTime.now().millisecondsSinceEpoch}),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (mounted) setState(() { m['status'] = 'COMPLETED'; m['completed'] = true; _sortMatches(); });
      _msg('Match COMPLETED mark ho gaya.');
    } else {
      _msg('Match complete mark nahi hua. Firebase Rules check karein.');
    }
  }

  void _showVotingManagerDialog() {
    if (!_can('voting_view') && !_can('voting_manage')) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Voting & Admin Picks'),
        content: SizedBox(
          width: double.maxFinite,
          height: 430,
          child: _matches.isEmpty
              ? const Center(child: Text('Abhi koi match available nahi hai.'))
              : ListView.builder(
                  itemCount: _matches.length,
                  itemBuilder: (_, index) {
                    final match = _matches[index];
                    return Card(
                      child: ListTile(
                        title: Text((match['title'] ?? 'Match').toString()),
                        subtitle: Text('${match['map'] ?? '-'} • ${match['mode'] ?? '-'}'),
                        trailing: Wrap(
                          spacing: 4,
                          children: [
                            if (_can('voting_view') || _can('matches_view'))
                              IconButton(
                                tooltip: 'View Admin Picks',
                                icon: const Icon(Icons.leaderboard, color: Color(0xFFF59E0B)),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _showAdminSelectionLeaderboard(match);
                                },
                              ),
                            if (_can('voting_manage'))
                              IconButton(
                                tooltip: 'Configure Voting Admins',
                                icon: const Icon(Icons.how_to_vote, color: Colors.lightBlueAccent),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _configureMatchVotingAdmins(match);
                                },
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  void _runCoAdminAction(String permission, VoidCallback action) {
    if (!_can(permission)) {
      _msg('Is option ki permission Super Admin se ON karwao.');
      return;
    }
    action();
  }

  Widget _adminQuickActions() {
    final width = (MediaQuery.of(context).size.width - 44) / 3;
    final completed = _matches.where((dynamic m) => m is Map && _isMatchCompleted(m)).map((dynamic m) => m as Map).toList()
      ..sort((a, b) => _num(b['startAt']).compareTo(_num(a['startAt'])));
    Widget tile(Widget child) => SizedBox(width: width, child: child);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 6,
        runSpacing: 8,
        children: [
          if (isSuperAdmin) tile(_quickAction(Icons.admin_panel_settings, 'Co-Admin', _users.where((u) => u['role'] == 'coadmin').length, _showCoAdminDialog)),
          if (_can('deposits_view')) tile(_quickAction(Icons.account_balance_wallet, 'Deposits', _deps.length, _showPendingDepositsDialog)),
          if (_can('withdrawals_view')) tile(_quickAction(Icons.payments, 'Withdrawals', _withs.length, _showPendingWithdrawalsDialog)),
          if (_can('players_view')) tile(_quickAction(Icons.groups, 'All Players', _users.length, _showAllPlayersDialog)),
          if (_can('matches_manage')) tile(_quickAction(Icons.add, '+ Create', null, _addMatch)),
          if (_can('matches_view')) tile(_quickAction(Icons.check_circle, 'Completed', completed.length, () => _showCompletedMatchesDialog(completed), iconColor: const Color(0xFF10B981), badgeColor: const Color(0xFF10B981))),
        ],
      ),
    );
  }

  void _showCompletedMatchesDialog(List<Map> completed) {
    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: Text('Completed Matches (${completed.length})', style: const TextStyle(fontSize: 16)),
      content: SizedBox(
        width: double.maxFinite,
        height: 440,
        child: completed.isEmpty
            ? const Center(child: Text('Abhi koi completed match nahi hai.'))
            : ListView.builder(
                itemCount: completed.length,
                itemBuilder: (_, i) {
                  final m = completed[i];
                  final count = _matchPlayerCount(m);
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${m['title'] ?? 'Match'}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text('${m['map'] ?? '-'} • ${m['mode'] ?? '-'}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        Text(_smartMatchTime(m), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        const SizedBox(height: 6),
                        Row(children: [
                          Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(color: const Color(0xFF10B981).withOpacity(.16), borderRadius: BorderRadius.circular(8)), child: const Text('COMPLETED', style: TextStyle(color: Color(0xFF10B981), fontSize: 10, fontWeight: FontWeight.bold))),
                          const SizedBox(width: 8),
                          Text('$count/${_num(m['slots'])} Players', style: const TextStyle(fontSize: 11)),
                        ]),
                        const SizedBox(height: 8),
                        Wrap(spacing: 8, children: [
                          OutlinedButton(onPressed: () => _showPlayers(m), child: const Text('Players')),
                          OutlinedButton(onPressed: () => _showMatchHisaab(m), child: const Text('Hisaab')),
                        ]),
                      ]),
                    ),
                  );
                },
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ));
  }

  Widget _quickAction(IconData icon, String label, int? count, VoidCallback onTap, {Color iconColor = const Color(0xFFF59E0B), Color badgeColor = const Color(0xFFF59E0B)}) => Card(margin: EdgeInsets.zero, child: InkWell(
    onTap: onTap, borderRadius: BorderRadius.circular(12), child: Padding(padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 3), child: Column(mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 19, color: iconColor), if (count != null) ...[const SizedBox(width: 5), Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: badgeColor, borderRadius: BorderRadius.circular(10)), child: Text('$count', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 11)))] ]),
      const SizedBox(height: 4), Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
    ])),
  ));

  void _showAllPlayersDialog() {
    if (!isAdmin) return;
    final searchC = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final q = searchC.text.trim().toLowerCase();
          final filtered = _users.where((u) {
            final ign = '${u['ign'] ?? ''}'.toLowerCase();
            final email = '${u['email'] ?? ''}'.toLowerCase();
            final bgmiId = '${u['bgmiId'] ?? ''}'.toLowerCase();
            return q.isEmpty || ign.contains(q) || email.contains(q) || bgmiId.contains(q);
          }).toList();
          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: Text('All Players (${_users.length})', style: const TextStyle(fontSize: 16)),
            content: SizedBox(
              width: double.maxFinite,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    controller: searchC,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search Name, Email or BGMI ID',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('Koi player nahi mila'))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final u = filtered[i];
                              final ign = (u['ign'] ?? 'Player').toString();
                              final wallet = _num(u['wallet']);
                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              ign,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '₹$wallet',
                                            textAlign: TextAlign.right,
                                            style: const TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold, fontSize: 13),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        (u['email'] ?? '-').toString(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12, color: Colors.white70),
                                      ),
                                      Text(
                                        'BGMI ID: ${u['bgmiId'] ?? '-'}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12, color: Colors.white70),
                                      ),
                                      const SizedBox(height: 7),
                                      Row(
                                        children: [
                                          if (isSuperAdmin) Expanded(
                                            child: TextButton.icon(
                                              style: TextButton.styleFrom(
                                                foregroundColor: const Color(0xFF10B981),
                                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                                                visualDensity: VisualDensity.compact,
                                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              ),
                                              icon: const Icon(Icons.add_circle, size: 16),
                                              label: const Text('Add Balance', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11)),
                                              onPressed: () => _addManualBalance(u),
                                            ),
                                          ),
                                          Expanded(
                                            child: TextButton.icon(
                                              style: TextButton.styleFrom(
                                                foregroundColor: Colors.lightBlueAccent,
                                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                                                visualDensity: VisualDensity.compact,
                                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              ),
                                              icon: const Icon(Icons.history, size: 16),
                                              label: const Text('History', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11)),
                                              onPressed: () => _showHistory(u),
                                            ),
                                          ),
                                          if (isSuperAdmin) Expanded(
                                            child: TextButton.icon(
                                              style: TextButton.styleFrom(
                                                foregroundColor: const Color(0xFFF59E0B),
                                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                                                visualDensity: VisualDensity.compact,
                                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                              ),
                                              icon: const Icon(Icons.emoji_events, size: 16),
                                              label: const Text('Prize', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11)),
                                              onPressed: () => _sendPrize(u),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          );
        },
      ),
    );
  }

  int _historyTimestamp(Map entry) {
    for (final key in ['createdAt', 'timestamp', 'timeStamp', 'updatedAt', 'date']) {
      final value = entry[key];
      final parsed = int.tryParse(value?.toString() ?? '');
      if (parsed != null && parsed > 0) return parsed < 100000000000 ? parsed * 1000 : parsed;
      if (value is String) {
        final dt = DateTime.tryParse(value);
        if (dt != null) return dt.millisecondsSinceEpoch;
      }
    }
    final rawTime = (entry['time'] ?? '').toString().trim();
    final parsedTime = DateTime.tryParse(rawTime);
    if (parsedTime != null) return parsedTime.millisecondsSinceEpoch;
    // Legacy history strings use dd/MM/yyyy HH:mm.
    final dateAndTime = rawTime.split(' ');
    if (dateAndTime.length == 2) {
      final dateParts = dateAndTime[0].split('/');
      final timeParts = dateAndTime[1].split(':');
      if (dateParts.length == 3 && timeParts.length == 2) {
        final day = int.tryParse(dateParts[0]);
        final month = int.tryParse(dateParts[1]);
        final year = int.tryParse(dateParts[2]);
        final hour = int.tryParse(timeParts[0]);
        final minute = int.tryParse(timeParts[1]);
        if (day != null && month != null && year != null && hour != null && minute != null &&
            month >= 1 && month <= 12 && day >= 1 && day <= 31 && hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59) {
          return DateTime(year, month, day, hour, minute).millisecondsSinceEpoch;
        }
      }
    }
    // Wallet transaction keys are generated from microsecondsSinceEpoch.
    final id = int.tryParse((entry['id'] ?? '').toString());
    if (id != null && id > 0) return id > 100000000000000 ? id ~/ 1000 : id;
    return 0;
  }

  String _formatHistoryDateTime(Map entry) {
    final millis = _historyTimestamp(entry);
    if (millis <= 0) return 'Date/time unavailable';
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final day = dt.day.toString().padLeft(2, '0');
    final month = dt.month.toString().padLeft(2, '0');
    final year = dt.year.toString().padLeft(4, '0');
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$day/$month/$year $hour:$minute';
  }

  void _showHistory([Map? player]) {
    final list = [];
    final target = player == null ? _users : [player];
    for (final u in target) {
      if (u['txns'] is Map) {
        (u['txns'] as Map).forEach((txnKey, v) {
          if (v is Map) list.add({
            ...Map<String, dynamic>.from(v),
            'id': txnKey.toString(),
            'ign': u['ign'] ?? 'Player',
            '_historyKind': 'wallet',
          });
        });
      }
    }
    list.sort((a, b) => _historyTimestamp(b).compareTo(_historyTimestamp(a)));
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(player == null ? 'All Players History (${list.length})' : '${player['ign']} History (${list.length})', style: const TextStyle(fontSize: 15)),
        content: SizedBox(
          width: double.maxFinite,
          height: 360,
          child: list.isEmpty
              ? const Center(child: Text('Koi history nahi mili'))
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final t = list[i];
                    return ListTile(
                      dense: true,
                      title: Text('${player == null ? '${t['ign']} • ' : ''}${t['title']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: Text(
                        '${t['sub'] ?? ''} • ${t['status'] ?? ''}\n${_formatHistoryDateTime(t)}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: Text('₹${t['amt']}', style: const TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold)),
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }


  Future<void> _showTimedAd({required String title, required String url, required int? seconds, required VoidCallback onContinue}) async {
    final trimmedUrl = url.trim();
    final uri = _resolveAdTarget(trimmedUrl);
    if (trimmedUrl.isEmpty || uri == null) {
      if (seconds == null) {
        _msg('Reward Ad link valid nahi hai. Admin se valid Adsterra URL set karwayein.');
        return;
      }
      onContinue();
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AdViewerDialog(title: title, url: uri.toString(), seconds: seconds, onContinue: onContinue, openExternalOnClose: seconds == null),
    );
  }

  void _startJoinAd(Map m) {
    final isFreeScrim = _num(m['fee']) == 0 || (m['mode'] ?? '').toString().toLowerCase().contains('free');
    if (isFreeScrim) {
      final required = _num(m['requiredAds'] ?? _adLimits['freeScrimAdsRequired']).toInt().clamp(0, 20);
      if (required == 0) { _join(m); return; }
      _showUnityRewarded(freeScrimMatch: m);
    }
    else { _showTimedAd(title: 'Sponsored Link', url: _joinAdUrl, seconds: 10, onContinue: () => _join(m)); }
  }

  void _showRoomAfterAd(Map m) {
    // Room details are shown directly; the match release-time check remains active.
    if (!mounted) return;
      if (!_roomAvailable(m)) {
        showDialog(context: context, builder: (ctx) => AlertDialog(
          title: const Text('Room ID / Password'),
          content: const Text('Room ID & Password match start hone se 15 minutes pehle yahin show hoga.'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ));
        return;
      }
      showDialog(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Match Room Details'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_slotNumberFor(m, widget.uid) > 0)
            Align(alignment: Alignment.centerLeft, child: Text('Your Slot: #${_slotNumberFor(m, widget.uid)}', style: const TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold))),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: SelectableText('Room ID: ${m['rId']}')),
            TextButton.icon(onPressed: () async {
              await Clipboard.setData(ClipboardData(text: '${m['rId'] ?? ''}'));
              if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Room ID copied!')));
            }, icon: const Icon(Icons.copy, size: 16), label: const Text('Copy')),
          ]),
          Row(children: [
            Expanded(child: SelectableText('Password: ${m['rPass']}')),
            TextButton.icon(onPressed: () async {
              await Clipboard.setData(ClipboardData(text: '${m['rPass'] ?? ''}'));
              if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Password copied!')));
            }, icon: const Icon(Icons.copy, size: 16), label: const Text('Copy')),
          ]),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ));
  }

  void _saveAdAndPromoConfig() async {
    _joinAdUrl = _joinAdUrlController.text.trim();
    _roomAdUrl = _roomAdUrlController.text.trim();
    _promoImageUrl = _promoImageUrlController.text.trim();
    _promoClickUrl = _promoClickUrlController.text.trim();
    final referralBonus = int.tryParse(_referralBonusController.text.trim());
    if (referralBonus == null || referralBonus < 0 || referralBonus > 1000000) { _msg('Referral bonus 0 se 1,000,000 coins ke beech hona chahiye.'); return; }
    final watchCap = int.tryParse(_watchCapController.text.trim());
    final freeRequired = int.tryParse(_freeScrimRequiredController.text.trim());
    if (watchCap == null || watchCap < 1 || watchCap > 1000 || freeRequired == null || freeRequired < 1 || freeRequired > 20) {
      _msg('Ad Limits: Watch & Earn cap 1-1000 aur Free Scrim ads 1-20 ke beech rakhein.');
      return;
    }
    for (final key in const ['telegram', 'youtube', 'instagram']) {
      final fields = _channelTaskControllers[key]!;
      final title = fields['title']!.text.trim();
      final url = Uri.tryParse(fields['url']!.text.trim());
      final coins = int.tryParse(fields['coins']!.text.trim());
      if (title.isEmpty || url == null || url.scheme != 'https' || url.host.isEmpty || coins == null || coins < 0) {
        _msg('Official Channel Tasks: title, valid HTTPS URL aur non-negative coin reward check karein.');
        return;
      }
    }
    final data = {
      'joinAdUrl': _joinAdUrl,
      'roomAdUrl': _roomAdUrl,
      'promoImageUrl': _promoImageUrl,
      'promoClickUrl': _promoClickUrl,
      'promoEnabled': _promoEnabled,
      'adsterraBannerCode': _adsterraBannerCodeController.text.trim(),
      'autoBannerAdEnabled': _autoBannerAdEnabled,
      'adLimits': {
        'watchAndEarnDailyCap': int.tryParse(_watchCapController.text.trim()) ?? 10,
        'freeScrimAdsRequired': int.tryParse(_freeScrimRequiredController.text.trim()) ?? 3,
        'taskClaimAdsUnlimited': true,
      },
      'channelTasks': {
        for (final key in const ['telegram', 'youtube', 'instagram'])
          key: {
            'enabled': _channelTaskEnabled[key] == true,
            'title': _channelTaskControllers[key]!['title']!.text.trim(),
            'subtitle': _channelTaskControllers[key]!['subtitle']!.text.trim(),
            'url': _channelTaskControllers[key]!['url']!.text.trim(),
            'coins': int.tryParse(_channelTaskControllers[key]!['coins']!.text.trim()) ?? 0,
          },
      },
    };
    _adsterraBannerCode = _adsterraBannerCodeController.text.trim();
    final res = await http.patch(Uri.parse('$kDbUrl/config.json?auth=${widget.token}'), body: jsonEncode(data));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final referralSave = await http.patch(
        Uri.parse('$kDbUrl/appConfig/referral.json?auth=${widget.token}'),
        body: jsonEncode({'bonusCoins': referralBonus}),
      );
      if (referralSave.statusCode < 200 || referralSave.statusCode >= 300) {
        _msg('Main settings saved, lekin referral bonus save nahi hua (HTTP ${referralSave.statusCode}).');
        return;
      }
      _referralBonusCoins = referralBonus;
      _msg('Ad, Promo, Referral Bonus aur Official Channel Task settings saved!');
      if (mounted) setState(() {});
    } else {
      _msg('Settings save nahi hui. Firebase permission check karein.');
    }
  }

  Future<void> _loadChat() async {
    final res = await http.get(Uri.parse('$kDbUrl/chat.json?auth=' + widget.token));
    if (res.statusCode == 200) {
      final list = <Map>[];
      if (res.body != 'null') (jsonDecode(res.body) as Map).forEach((k, v) { if (v is Map) list.add({...v, 'id': k}); });
      list.sort((a,b) { final p = (b['pinned'] == true ? 1 : 0).compareTo(a['pinned'] == true ? 1 : 0); return p != 0 ? p : _num(a['createdAt']).compareTo(_num(b['createdAt'])); });
      if (mounted) setState(() => _chatMessages = list);
    }
  }
  Future<void> _sendChat() async {
    final msg = _chatC.text.trim();
    if (msg.isEmpty) return;
    final modRes = await http.get(Uri.parse('$kDbUrl/chatModeration/' + widget.uid + '.json?auth=' + widget.token));
    final mod = modRes.statusCode == 200 && modRes.body != 'null' ? jsonDecode(modRes.body) as Map : <String,dynamic>{};
    final until = _num(mod['muteUntil']);
    if (until > DateTime.now().millisecondsSinceEpoch) return _msg('Aap muted hain. ' + (((until - DateTime.now().millisecondsSinceEpoch) / 60000).ceil()).toString() + ' minute baad try karein.');
    final privileged = isAdmin;
    final hasLink = RegExp(r'(https?://|www\.|t\.me/|discord\.gg/|chat\.whatsapp\.com/)', caseSensitive: false).hasMatch(msg);
    if (!privileged && hasLink) return _msg('Players chat mein links/invites allowed nahi hain.');
    final badWords = ['fuck','shit','bitch','asshole','madarchod','bhenchod','behenchod','chutiya','gandu','harami','randi','mc','bc'];
    final found = !privileged && badWords.any((w) => RegExp(r'(^|[^a-z])' + RegExp.escape(w) + r'([^a-z]|$)', caseSensitive:false).hasMatch(msg));
    if (found) {
      final strikes = _num(mod['strikes']) + 1;
      if (strikes == 1) return _msg('Warning 1/3: abusive language allowed nahi hai.');
      return _msg('Abusive language allowed nahi hai. Agla message bhejne se pehle language change karein.');
    }
    final data = {'uid': widget.uid, 'ign': _ign, 'email': widget.email, 'message': msg, 'createdAt': DateTime.now().millisecondsSinceEpoch, 'pinned': false, 'role': isSuperAdmin ? 'superadmin' : (_isCoAdmin ? 'coadmin' : 'player')};
    final res = await http.post(Uri.parse('$kDbUrl/chat.json?auth=' + widget.token), body: jsonEncode(data));
    if (res.statusCode >= 200 && res.statusCode < 300) { _chatC.clear(); await _loadChat(); } else { _msg('Message send nahi hua. Firebase Rules check karein.'); }
  }
  Future<void> _chatAction(Map m, String action) async {
    if (!_can('chat_moderate')) return _msg('Chat moderation permission nahi hai.');
    final path = '$kDbUrl/chat/' + m['id'].toString() + '.json?auth=' + widget.token;
    final res = action == 'delete' ? await http.delete(Uri.parse(path)) : await http.patch(Uri.parse(path), body: jsonEncode({'pinned': m['pinned'] != true}));
    if (res.statusCode >= 200 && res.statusCode < 300) await _loadChat(); else _msg('Chat action failed. Firebase Rules check karein.');
  }
  Widget _chatPage() {
    // reverse:true ke saath newest message index 0 par rakhein.
    final sorted = [..._chatMessages]..sort((a,b) => _num(b['createdAt']).compareTo(_num(a['createdAt'])));
    return Column(children: [
      Padding(padding: const EdgeInsets.all(10), child: Row(children: [const Expanded(child: Text('SK ESPORTS Community Chat', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFF59E0B)))), IconButton(onPressed: _loadChat, icon: const Icon(Icons.refresh))])),
      Expanded(child: sorted.isEmpty ? const Center(child: Text('Abhi chat khaali hai. Pehla message bhejein!')) : ListView.builder(
        reverse: true,
        shrinkWrap: false,
        itemCount: sorted.length,
        itemBuilder: (_, i) {
        final m = sorted[i];
        final ign = m['ign']?.toString() ?? 'Player';
        return Card(child: ListTile(
          leading: CircleAvatar(child: Text(ign.isNotEmpty ? ign[0].toUpperCase() : 'P')),
          title: Row(children: [Expanded(child: Text(ign, style: const TextStyle(fontWeight: FontWeight.bold))), if (m['pinned'] == true) const Icon(Icons.push_pin, color: Colors.amber, size: 16)]),
          subtitle: Text(m['message']?.toString() ?? ''),
          trailing: _can('chat_moderate') ? PopupMenuButton<String>(onSelected: (v) => _chatAction(m, v), itemBuilder: (_) => [PopupMenuItem(value: 'pin', child: Text(m['pinned'] == true ? 'Unpin' : 'Pin')), const PopupMenuItem(value: 'delete', child: Text('Delete'))]) : null,
        ));
      })),
      SafeArea(child: Padding(padding: const EdgeInsets.all(10), child: Row(children: [Expanded(child: TextField(controller: _chatC, minLines: 1, maxLines: 4, decoration: const InputDecoration(hintText: 'Message as BGMI IGN', border: OutlineInputBorder()))), const SizedBox(width: 8), IconButton(onPressed: _sendChat, icon: const Icon(Icons.send, color: Color(0xFFF59E0B)))]))),
    ]);
  }
  Future<void> _saveAboutRules() async {
    final links = <Map<String,String>>[];
    for (final line in _aboutLinksC.text.split('\n')) {
      final parts = line.split('|');
      if (parts.length < 2) continue;
      final label = parts.first.trim(), url = parts.sublist(1).join('|').trim();
      if (label.isNotEmpty && (url.startsWith('https://') || url.startsWith('http://')) && Uri.tryParse(url) != null) links.add({'label': label, 'url': url});
    }
    final res = await http.patch(Uri.parse('$kDbUrl/config.json?auth=' + widget.token), body: jsonEncode({'aboutLinks': links, 'rulesText': _rulesC.text.trim()}));
    if (res.statusCode >= 200 && res.statusCode < 300) { setState(() { _aboutLinks = links; _rulesText = _rulesC.text.trim(); }); _msg('About & Rules save ho gaye.'); } else _msg('About & Rules save nahi hue. Firebase Rules check karein.');
  }
  Future<String> _freshAdminToken() async {
    final sp = await SharedPreferences.getInstance();
    final refreshToken = sp.getString('rt');
    if (refreshToken == null || refreshToken.isEmpty) {
      throw Exception('Login session expire hai. Logout karke dobara login karein.');
    }
    final response = await http.post(
      Uri.parse('https://securetoken.googleapis.com/v1/token?key=$kApiKey'),
      body: {'grant_type': 'refresh_token', 'refresh_token': refreshToken},
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('Session refresh failed HTTP ${response.statusCode}: ${response.body}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final freshRefreshToken = data['refresh_token']?.toString();
    if (freshRefreshToken != null && freshRefreshToken.isNotEmpty) {
      await sp.setString('rt', freshRefreshToken);
    }
    return data['id_token'].toString();
  }

  Future<void> _toggleCoAdmin(Map user) async {
    if (!isSuperAdmin || user['email']?.toString().toLowerCase() == kAdmin.toLowerCase()) return;
    final uid = (user['uid'] ?? '').toString();
    if (uid.isEmpty) { _msg('Player UID nahi mila; role change nahi hua.'); return; }
    final make = user['role'] != 'coadmin';
    try {
      final token = await _freshAdminToken();
      final res = await http.patch(
        Uri.parse('$kDbUrl/users/${Uri.encodeComponent(uid)}.json?auth=${Uri.encodeQueryComponent(token)}'),
        body: jsonEncode({'role': make ? 'coadmin' : 'player'}),
      ).timeout(const Duration(seconds: 20));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final permissionUrl = Uri.parse('$kDbUrl/adminPermissions/$uid.json?auth=${Uri.encodeQueryComponent(token)}');
        final permissionResult = make
            ? await http.put(permissionUrl, body: jsonEncode({for (final key in _permissionLabels.keys) key: false}))
            : await http.delete(permissionUrl);
        if (permissionResult.statusCode < 200 || permissionResult.statusCode >= 300) {
          _msg('Role update ho gaya, lekin permissions reset nahi hui (HTTP ${permissionResult.statusCode}).');
          return;
        }
        if (!mounted) return;
        setState(() {
          final index = _users.indexWhere((u) => (u['uid'] ?? '').toString() == uid);
          if (index >= 0) _users[index]['role'] = make ? 'coadmin' : 'player';
        });
        _msg(make ? 'Co-Admin bana diya. Sab permissions OFF hain.' : 'Co-Admin role aur permissions hata di gayi.');
      } else {
        _msg('Role update failed (HTTP ${res.statusCode}): ${res.body}');
      }
    } catch (e) {
      _msg('Role update nahi hua: $e');
    }
  }
  int get _activeCoAdminCount => _users.where((u) => u['email']?.toString().toLowerCase() != kAdmin.toLowerCase() && u['role'] == 'coadmin').length;


  Future<void> _editCoAdminPermissions(Map user) async {
    if (!isSuperAdmin) return;
    final uid = (user['uid'] ?? '').toString();
    if (uid.isEmpty) return;
    Map<String, dynamic> values = {};
    try {
      final token = await _freshAdminToken();
      final response = await http.get(
        Uri.parse('$kDbUrl/adminPermissions/${Uri.encodeComponent(uid)}.json')
            .replace(queryParameters: {'auth': token}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return _msg('Permissions read failed (HTTP ${response.statusCode}): ${response.body}');
      if (response.body != 'null') values = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    } catch (e) {
      return _msg('Permissions load nahi hui: $e');
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setPermissionState) => AlertDialog(
          title: Text('Permissions • ${user['ign'] ?? user['name'] ?? 'Co-Admin'}'),
          content: SizedBox(
            width: double.maxFinite,
            height: 460,
            child: ListView(
              children: _permissionLabels.entries.map((entry) => SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(entry.value, style: const TextStyle(fontSize: 13)),
                value: values[entry.key] == true,
                onChanged: (enabled) => setPermissionState(() => values[entry.key] = enabled),
              )).toList(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final payload = <String, bool>{};
                for (final key in _permissionLabels.keys) { payload[key] = values[key] == true; }
                final saveToken = await _freshAdminToken();
                final save = await http.put(
                  Uri.parse('$kDbUrl/adminPermissions/${Uri.encodeComponent(uid)}.json')
                      .replace(queryParameters: {'auth': saveToken}),
                  body: jsonEncode(payload),
                ).timeout(const Duration(seconds: 20));
                if (save.statusCode < 200 || save.statusCode >= 300) {
                  _msg('Permission save failed (HTTP ${save.statusCode}).');
                  return;
                }
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                _msg('Co-Admin permissions save ho gayi.');
              },
              child: const Text('Save Permissions'),
            ),
          ],
        ),
      ),
    );
  }

  void _showCoAdminDialog() {
    if (!isSuperAdmin) return;
    final searchC = TextEditingController();
    int selectedTab = 0;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final q = searchC.text.trim().toLowerCase();
          final players = _users.where((u) {
            if (u['email']?.toString().toLowerCase() == kAdmin.toLowerCase()) return false;
            final name = (u['name'] ?? '').toString().toLowerCase();
            final ign = (u['ign'] ?? '').toString().toLowerCase();
            final email = (u['email'] ?? '').toString().toLowerCase();
            return q.isEmpty || name.contains(q) || ign.contains(q) || email.contains(q);
          }).toList();
          final coAdmins = players.where((u) => u['role'] == 'coadmin').toList();
          final active = coAdmins.length;
          final visibleUsers = selectedTab == 0 ? players : coAdmins;

          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: Text('Co-Admin Management ($active)', style: const TextStyle(fontSize: 16)),
            content: SizedBox(
              width: double.maxFinite,
              height: 460,
              child: Column(
                children: [
                  TextField(
                    controller: searchC,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search Name, IGN or Email...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('All Players'),
                          selected: selectedTab == 0,
                          onSelected: (_) => setDialogState(() => selectedTab = 0),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: Text('Co-Admins ($active)'),
                          selected: selectedTab == 1,
                          onSelected: (_) => setDialogState(() => selectedTab = 1),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: visibleUsers.isEmpty
                        ? Center(
                            child: Text(
                              selectedTab == 1 ? 'No Co-Admins added yet' : 'Koi player nahi mila',
                              textAlign: TextAlign.center,
                            ),
                          )
                        : ListView.builder(
                            itemCount: visibleUsers.length,
                            itemBuilder: (_, i) {
                              final u = visibleUsers[i];
                              final isCoAdmin = u['role'] == 'coadmin';
                              final ign = (u['ign'] ?? u['name'] ?? 'Player').toString();
                              final email = (u['email'] ?? '').toString();
                              return Card(
                                margin: const EdgeInsets.only(bottom: 7),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              ign,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                            ),
                                          ),
                                          if (isCoAdmin)
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF59E0B).withOpacity(0.18),
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                              child: const Text(
                                                'CO-ADMIN',
                                                maxLines: 1,
                                                style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFF59E0B)),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(email, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.end,
                                        children: [
                                          if (isCoAdmin) IconButton(
                                            tooltip: 'Set Permissions',
                                            icon: const Icon(Icons.tune, color: Color(0xFFF59E0B)),
                                            onPressed: () => _editCoAdminPermissions(u),
                                          ),
                                          TextButton(
                                            onPressed: () async {
                                              await _toggleCoAdmin(u);
                                              if (ctx.mounted) setDialogState(() {});
                                            },
                                            child: Text(selectedTab == 1 ? 'Remove' : (isCoAdmin ? 'Remove' : 'Make Co-Admin')),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          );
        },
      ),
    ).then((_) => searchC.dispose());
  }

  Future<void> _configureMatchVotingAdmins(Map match) async {
    if (!_can('voting_manage')) return _msg('Voting manage permission nahi hai.');
    List<Map<String,dynamic>> available;
    try {
      available = await _loadRegisteredAdmins();
    } catch (e) {
      return _msg(e.toString().replaceAll('Exception: ', ''));
    }
    final existing = match['votingAdmins'] is List
        ? List<Map<String,dynamic>>.from((match['votingAdmins'] as List).whereType<Map>().map((x) => Map<String,dynamic>.from(x)))
        : <Map<String,dynamic>>[];
    final selected = <String>{...existing.map((x) => (x['uid'] ?? '').toString()).where((x) => x.isNotEmpty)};
    bool enabled = match['adminSelectionEnabled'] == true || existing.isNotEmpty;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) {
        return AlertDialog(
          title: Text('Voting Admins • ${match['title'] ?? 'Match'}'),
          content: SizedBox(
            width: double.maxFinite,
            height: 440,
            child: Column(children: [
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Admin Voting ON / OFF'), subtitle: const Text('ON: Player must select one admin before joining. OFF: Selection not required.'), value: enabled, onChanged: (v) => setDialogState(() => enabled = v)),
              const Divider(),
              const Align(alignment: Alignment.centerLeft, child: Text('Select admins for this match:', style: TextStyle(fontWeight: FontWeight.bold))),
              const SizedBox(height: 6),
              const SizedBox(height: 6),
              Expanded(child: ListView(
                children: available.map((a) {
                  final uid = (a['uid'] ?? '').toString();
                  final checked = selected.contains(uid);
                  return CheckboxListTile(
                    dense: true,
                    value: checked,
                    title: Text((a['name'] ?? 'Admin').toString()),
                    subtitle: Text(a['isSuperAdmin'] == true ? 'Super Admin' : 'Co-Admin'),
                    onChanged: (v) => setDialogState(() {
                      if (v == true) {
                        selected.add(uid);
                        enabled = true;
                      } else {
                        selected.remove(uid);
                      }
                    }),
                  );
                }).toList(),
              )),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final chosen = available.where((a) => selected.contains((a['uid'] ?? '').toString())).map((a) => {'uid': a['uid'], 'name': a['name'], 'role': a['role'], 'isSuperAdmin': a['isSuperAdmin'] == true}).toList();
                if (enabled && chosen.isEmpty) return _msg('Voting ON karne ke liye kam se kam ek admin select karein.');
                // Keep the selected admin list when voting is OFF, so it can be
                // re-enabled without selecting every admin again.
                final payload = {'adminSelectionEnabled': enabled, 'votingAdmins': chosen};
                final res = await http.patch(
                  Uri.parse('$kDbUrl/matches/${match['id']}.json?auth=${widget.token}'),
                  body: jsonEncode(payload),
                );
                if (res.statusCode < 200 || res.statusCode >= 300) return _msg('Voting Admin settings save nahi hui. Firebase Rules check karein.');
                match.addAll(payload);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) setState(() {});
                _msg(enabled ? '${chosen.length} Voting Admins saved. Player join se pehle admin select karega.' : 'Admin Voting OFF saved.');
              },
              child: const Text('Save Match Admins'),
            ),
          ],
        );
      }),
    );
  }

  Future<void> _join(Map m) async {
    // Always read the latest match settings from Firebase before showing Join.
    // The match card can contain stale data if Super Admin changed voting settings
    // after this player's match list was loaded.
    final matchId = (m['id'] ?? '').toString();
    if (matchId.isEmpty) return _msg('Match ID nahi mila. Refresh karke dobara try karein.');
    try {
      final latest = await http.get(Uri.parse('$kDbUrl/matches/$matchId.json?auth=${widget.token}')).timeout(const Duration(seconds: 15));
      if (latest.statusCode != 200 || latest.body.trim() == 'null') {
        return _msg('Latest match settings load nahi hui (HTTP ${latest.statusCode}). Refresh karke try karein.');
      }
      final latestData = jsonDecode(latest.body);
      if (latestData is! Map) return _msg('Match settings invalid hain. Super Admin ko inform karein.');
      m.addAll(Map<String, dynamic>.from(latestData));
      m['id'] = matchId;
    } catch (e) {
      return _msg('Match settings load nahi hui: ${e.toString().replaceAll('Exception: ', '')}');
    }
    final adminOptions = m['votingAdmins'] is List
        ? List<Map<String,dynamic>>.from((m['votingAdmins'] as List).whereType<Map>().map((x) => Map<String,dynamic>.from(x)).where((x) => (x['uid'] ?? '').toString().isNotEmpty))
        : <Map<String,dynamic>>[];
    // Any configured admin list makes voting compulsory, even on older match records.
    // Explicit OFF must be respected even when a saved admin list is retained.
    // Older matches without the flag but with a saved list remain voting-enabled.
    final adminSelectionEnabled = m.containsKey('adminSelectionEnabled')
        ? m['adminSelectionEnabled'] == true
        : adminOptions.isNotEmpty;
    if (adminSelectionEnabled && adminOptions.isEmpty) {
      _msg('Is match ke Voting Admins Super Admin ne abhi set nahi kiye. Admin se configure karwayein.');
      return;
    }
    String selectedAdminUid = '';
    final teamSize = _teamSize(m);
    final mode = (m['mode'] ?? 'SOLO').toString().toUpperCase();
    final nameControllers = List.generate(teamSize, (i) => TextEditingController(text: i == 0 ? _ign : ''));
    final idControllers = List.generate(teamSize, (i) => TextEditingController(text: i == 0 && _bgmiId != 'Not Set' ? _bgmiId : ''));
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final fee = _num(m['fee']);
          final baseTotal = fee * teamSize;
          final payable = baseTotal;
          return AlertDialog(
            title: Text('Join $mode • ${m['title']}', style: const TextStyle(fontSize: 15)),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Rule: Har teammate ki BGMI Level 30+ ID required.', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 12)),
                  const SizedBox(height: 8),
                  if (adminSelectionEnabled) ...[
                    DropdownButtonFormField<String>(
                      value: selectedAdminUid.isEmpty ? null : selectedAdminUid,
                      decoration: const InputDecoration(labelText: 'Select Admin (Required)', border: OutlineInputBorder()),
                      items: adminOptions.map((x) => DropdownMenuItem<String>(value:x['uid'].toString(),child:Text((x['name'] ?? 'Admin').toString()+(x['isSuperAdmin']==true?' • Super Admin':' • Co-Admin'),overflow:TextOverflow.ellipsis))).toList(),
                      onChanged:(v)=>setDialogState(()=>selectedAdminUid=v ?? ''),
                    ),
                    const SizedBox(height:10),
                  ],
                  for (var i = 0; i < teamSize; i++) ...[
                    Align(alignment: Alignment.centerLeft, child: Text(i == 0 ? 'Team Leader' : 'Teammate ${i + 1}', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFF59E0B)))),
                    const SizedBox(height: 5),
                    TextField(controller: nameControllers[i], decoration: InputDecoration(labelText: 'BGMI Name (IGN) • ${i + 1}', border: const OutlineInputBorder())),
                    const SizedBox(height: 7),
                    TextField(controller: idControllers[i], keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(labelText: 'BGMI ID • ${i + 1}', border: const OutlineInputBorder())),
                    const SizedBox(height: 10),
                  ],
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0xFF0D141F), borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      'Entry Fee: ₹$baseTotal',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981)),
                onPressed: () async {
                  if(adminSelectionEnabled && selectedAdminUid.isEmpty) return _msg('Join confirm se pehle Admin select karein.');
                  final selectedAdmin = adminSelectionEnabled
                      ? adminOptions.firstWhere((x)=>x['uid'].toString()==selectedAdminUid)
                      : <String,dynamic>{};
                  final members = <Map<String, dynamic>>[];
                  for (var i = 0; i < teamSize; i++) {
                    final ign = nameControllers[i].text.trim();
                    final bgmiId = idControllers[i].text.trim();
                    if (ign.isEmpty || bgmiId.length < 10 || bgmiId.length > 11 || !RegExp(r'^\d{10,11}$').hasMatch(bgmiId)) {
                      return _msg('Teammate ${i + 1} ka sahi BGMI Name aur 10–11 digit ID dalein.');
                    }
                    members.add({'ign': ign, 'bgmiId': bgmiId});
                  }
                  if (_matchClosed(m) || _matchPlayerCount(m) >= _num(m['slots'])) {
                    Navigator.pop(ctx);
                    return _msg('Join band ho chuka hai ya team slots full hain.');
                  }
                  if (_wallet < payable) {
                    Navigator.pop(ctx);
                    setState(() => _tab = 1);
                    return _msg('Main Wallet balance kam hai!');
                  }
                  final oldBalance = _wallet;
                  final playerBalance = oldBalance - payable;
                  final now = DateTime.now();
                  final txnId = now.microsecondsSinceEpoch.toString();
                  final dt = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                  final leader = members.first;
                  final slotNumber = _nextSlotNumber(m);
                  final roster = <String, dynamic>{
                    'slotNumber': slotNumber,
                    'ign': leader['ign'],
                    'bgmiId': leader['bgmiId'],
                    'members': members,
                    'teamSize': teamSize,
                    'joinedAt': now.millisecondsSinceEpoch,
                    'feePaid': payable,
                    'baseFee': baseTotal,
                    if (adminSelectionEnabled) 'selectedAdminUid': selectedAdminUid,
                    if (adminSelectionEnabled) 'selectedAdminName': (selectedAdmin['name'] ?? 'Admin').toString(),
                  };
                  final txn = {
                    'title': 'Joined: ${m['title']}',
                    'sub': '$mode • $teamSize member(s) • Entry ₹$baseTotal • $dt',
                    'amt': payable,
                    'status': 'PAID',
                    'time': dt,
                  };
                  Navigator.pop(ctx);
                  try {
                    final patch = <String, dynamic>{
                      'users/${widget.uid}/wallet': playerBalance,
                      'users/${widget.uid}/ign': leader['ign'],
                      'users/${widget.uid}/bgmiId': leader['bgmiId'],
                      'users/${widget.uid}/txns/$txnId': txn,
                      'matches/${m['id']}/players/${widget.uid}': roster,
                      if (_num(m['fee']) == 0 || (m['mode'] ?? '').toString().toLowerCase().contains('free'))
                        'scrimAdProgress/${widget.uid}/${m['id']}': null,
                      };

                    final res = await http.patch(Uri.parse('$kDbUrl/.json?auth=${widget.token}'), body: jsonEncode(patch));
                    if (res.statusCode < 200 || res.statusCode >= 300) throw Exception('Atomic join fail hua (${res.statusCode}): ${res.body}. Wallet/slot update nahi hua.');
                    if (mounted) setState(() {
                      _ign = leader['ign'].toString();
                      _bgmiId = leader['bgmiId'].toString();
                      _wallet = playerBalance;
                      _txns.insert(0, {'id': txnId, ...txn});
                      final players = m['players'] is Map ? Map<String, dynamic>.from(m['players']) : <String, dynamic>{};
                      players[widget.uid] = roster;
                      m['players'] = players;
                      m['joined'] = players.length;
                      m['isJoined'] = true;
                    });
                    _msg('Team slot confirmed! Main Wallet ₹$payable paid.');
                  } catch (err) {
                    _msg(err.toString().replaceAll('Exception: ', ''));
                    _sync();
                  }
                },
                child: const Text('CONFIRM JOIN', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    ).then((_) {
      for (final c in nameControllers) { c.dispose(); }
      for (final c in idControllers) { c.dispose(); }
    });
  }

  void _deposit() {
        final amtC = TextEditingController(text: '50');

    final utrC = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
                 final amt = int.tryParse(amtC.text.trim()) ?? 0;

          final autoQr = 'https://api.qrserver.com/v1/create-qr-code/?size=220x220&data=${Uri.encodeComponent('upi://pay?pa=$_upiId&pn=SK%20ESPORTS&am=$amt&cu=INR')}';
          final img = _qrUrl.trim().isNotEmpty ? _qrUrl.trim() : autoQr;
          return AlertDialog(
            title: const Text('Add Money (Scan & Pay)', style: TextStyle(fontSize: 15)),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [

                                TextField(
                controller: amtC,
                keyboardType: TextInputType.number,
                onChanged: (_) => setS(() {}),
                decoration: const InputDecoration(labelText: 'Enter Amount (₹)', border: OutlineInputBorder()),
              ),

                const SizedBox(height: 8),
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(6),
                  child: Image.network(
                    img,
                    height: 150,
                    width: 150,
                    errorBuilder: (_, __, ___) => const Icon(Icons.qr_code_2, size: 120, color: Colors.black),
                  ),
                ),
                const SizedBox(height: 6),
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: _upiId));
                    _msg('UPI Copied!');
                  },
                  child: Text(
                    'UPI: $_upiId (Tap Copy)',
                    style: const TextStyle(color: Color(0xFF10B981), fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(controller: utrC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: '12-Digit UTR Number', border: OutlineInputBorder())),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981)),
                onPressed: () async {
                                              if (amt < 10) {
                          return _msg('Kam se kam ₹10 dalein!');
                                              }

                                          final utr = utrC.text.trim();
                        if (!RegExp(r'^\d{12}$').hasMatch(utr)) {
                          return _msg('Sahi 12-Digit UTR dalein!');
                        }
                        final depositId = DateTime.now().microsecondsSinceEpoch.toString();
                        final now = DateTime.now().millisecondsSinceEpoch;
                        final patch = <String, dynamic>{
                          'usedUtrs/$utr': {'uid': widget.uid, 'depositId': depositId, 'createdAt': now},
                          'deposits/$depositId': {
                            'uid': widget.uid,
                            'ign': _ign,
                            'amt': amt,
                            'utr': utr,
                            'status': 'PENDING',
                            'createdAt': now,
                          },
                          'users/${widget.uid}/txns/$depositId': {
                            'title': 'Wallet Deposit',
                            'sub': 'UTR: $utr • Submitted',
                            'amt': amt,
                            'status': 'PENDING',
                            'createdAt': now,
                          },
                        };
                        Navigator.pop(ctx);
                        final res = await http.patch(Uri.parse('$kDbUrl/.json?auth=${widget.token}'), body: jsonEncode(patch));
                        if (res.statusCode < 200 || res.statusCode >= 300) {
                          return _msg('UTR submit nahi hua. Ho sakta hai ye UTR pehle use ho chuka ho.');
                        }
                        _msg('UTR Submitted! Admin verify karte hi wallet mein add hoga.');
                },
                child: const Text('Submit UTR', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  void _withdraw() => _openWithdrawHub();

  void _openWithdrawHub() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF071326),
      barrierColor: Colors.black.withOpacity(.68),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        side: BorderSide(color: Color(0xFF183653), width: 1.2),
      ),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .76,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 72,
                    height: 5,
                    decoration: BoxDecoration(
                      color: const Color(0xFF52647D),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.account_balance_wallet_rounded,
                        color: Colors.white, size: 29),
                    const SizedBox(width: 13),
                    const Expanded(
                      child: Text('Withdraw Options',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w900,
                          )),
                    ),
                    Material(
                      color: const Color(0xFF1C3555),
                      shape: const CircleBorder(),
                      child: IconButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close_rounded,
                            color: Colors.white, size: 27),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _withdrawHubTile(
                  Icons.account_balance_wallet_rounded,
                  'Cash Payout',
                  'UPI / Bank',
                  'Min ₹50 • No Packs',
                  const Color(0xFF10D99A),
                  () {
                    Navigator.pop(sheetContext);
                    _openWithdrawScreen('CASH');
                  },
                ),
                const SizedBox(height: 12),
                _withdrawHubTile(
                  Icons.card_giftcard_rounded,
                  'Redeem Code',
                  'Google Play',
                  '₹10 / ₹20 / ₹50 / ₹100 / ₹250 / ₹500',
                  const Color(0xFFFFB51B),
                  () {
                    Navigator.pop(sheetContext);
                    _openWithdrawScreen('GOOGLE_PLAY_CODE');
                  },
                ),
                const SizedBox(height: 12),
                _withdrawHubTile(
                  Icons.sports_esports_rounded,
                  'BGMI UC',
                  'All 9 Packs',
                  'Change ID',
                  const Color(0xFF20D8F4),
                  () {
                    Navigator.pop(sheetContext);
                    _openWithdrawScreen('BGMI_UC');
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _withdrawHubTile(
    IconData icon,
    String title,
    String subtitle,
    String detail,
    Color color,
    VoidCallback onTap,
  ) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(25),
      child: Ink(
        height: 112,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: color.withOpacity(.075),
          border: Border.all(color: color, width: 1.7),
          borderRadius: BorderRadius.circular(25),
        ),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [color.withOpacity(.95), color.withOpacity(.24)],
                ),
                border: Border.all(color: color.withOpacity(.9), width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: color.withOpacity(.20),
                    blurRadius: 12,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: Icon(icon, color: Colors.white, size: 42),
            ),
            const SizedBox(width: 15),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      )),
                  const SizedBox(height: 3),
                  Text(subtitle,
                      style: const TextStyle(
                        color: Color(0xFFCBD5E1),
                        fontSize: 16,
                      )),
                  const SizedBox(height: 3),
                  Text(detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      )),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 54,
              height: 54,
              decoration: const BoxDecoration(
                color: Color(0xFF1B3557),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.chevron_right_rounded,
                  color: Colors.white, size: 38),
            ),
          ],
        ),
      ),
    ),
  );

  void _openWithdrawScreen(String type) {
    final isCash = type == 'CASH', isCode = type == 'GOOGLE_PLAY_CODE', isBgmi = type == 'BGMI_UC';
    final upiC=TextEditingController(text:_upiId),holderC=TextEditingController(text:_payoutHolder),accountC=TextEditingController(text:_payoutAccount),ifscC=TextEditingController(text:_payoutIfsc),amountC=TextEditingController(text:'50');
    String payoutMethod = _payoutType == 'BANK' && _payoutAccount.isNotEmpty
        ? 'Saved Bank'
        : _upiId.isNotEmpty
            ? 'Saved UPI'
            : _payoutAccount.isNotEmpty
                ? 'Saved Bank'
                : 'New UPI';
    bool saveDefault = false, submitting = false;
    String? coinRedeemRequestId;
    int? pendingCoinRedeemAmount;
    int selected = isCode ? 1000 : isBgmi ? 15 : 50;
    const bgmiPackData = <int, Map<String, int>>{
      15: {'uc': 12, 'bonus': 1},
      30: {'uc': 24, 'bonus': 2},
      75: {'uc': 60, 'bonus': 6},
      380: {'uc': 300, 'bonus': 60},
      750: {'uc': 600, 'bonus': 120},
      1900: {'uc': 1500, 'bonus': 450},
      3800: {'uc': 3000, 'bonus': 1050},
      7500: {'uc': 6000, 'bonus': 2400},
      16300: {'uc': 13040, 'bonus': 5140},
    };
    final packs = isCode ? const [1000,2000,5000,10000] : isBgmi ? const [15,30,75,380,750,1900,3800,7500,16300] : const <int>[];
    Navigator.push(context, MaterialPageRoute(builder: (screenContext) => StatefulBuilder(builder: (screenContext, refresh) {
      final cost = isCode ? selected ~/ 100 : selected;
      final enough = isCode ? _coins >= selected : _wallet >= selected;
      final title = isCash ? 'Cash Payout' : isCode ? 'Redeem Code' : 'BGMI UC';
      return Scaffold(
        backgroundColor: const Color(0xFF06090E),
        appBar: AppBar(title: Text(title),backgroundColor:const Color(0xFF0D141F)),
        body: SafeArea(child: ListView(padding:const EdgeInsets.all(16),children:[
          Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:const Color(0xFF0D141F),borderRadius:BorderRadius.circular(14),border:Border.all(color:const Color(0xFF1D2F45))),child:Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
            Text(isCode?'AVAILABLE COINS':'AVAILABLE CASH',style:const TextStyle(color:Color(0xFF94A3B8),fontSize:11,fontWeight:FontWeight.w800)),
            Text(isCode?'$_coins Coins':'₹$_wallet',style:const TextStyle(color:Color(0xFF10B981),fontSize:20,fontWeight:FontWeight.w900)),
          ])),
          const SizedBox(height:18),
          if (isCash) ...[
            const Text('CUSTOM CASH AMOUNT',style:TextStyle(color:Color(0xFFF59E0B),fontWeight:FontWeight.w900,fontSize:11,letterSpacing:.8)),
            const SizedBox(height:8),
            TextField(
              controller: amountC,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Amount (₹)',
                helperText: 'Minimum ₹50 • Maximum available balance ₹$_wallet',
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) => refresh(() => selected = int.tryParse(value.trim()) ?? 0),
            ),
          ] else ...[
            Text(isCode ? 'GOOGLE PLAY REDEEM PACKS' : 'ALL 9 BGMI UC PACKS',style:const TextStyle(color:Color(0xFFF59E0B),fontWeight:FontWeight.w900,fontSize:11,letterSpacing:.8)),
            const SizedBox(height:8),
            GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,mainAxisSpacing:9,crossAxisSpacing:9,childAspectRatio:2.05,children:packs.map((p){
              final active=p==selected;
              final packData=bgmiPackData[p];
              final label=isCode?'$p Coins • ₹${p~/100}': '₹$p';
              final detail=isBgmi?' ${packData!['uc']} UC + ${packData['bonus']} Bonus UC':'';
              return InkWell(onTap:()=>refresh(()=>selected=p),borderRadius:BorderRadius.circular(12),child:Container(decoration:BoxDecoration(color:active?const Color(0xFF12352D):const Color(0xFF0D141F),borderRadius:BorderRadius.circular(12),border:Border.all(color:active?const Color(0xFF10B981):const Color(0xFF1D2F45),width:active?1.5:1)),child:Center(child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[Text(label,style:TextStyle(color:active?const Color(0xFF10B981):Colors.white,fontWeight:FontWeight.w900)),if(isBgmi)Text(detail,style:const TextStyle(color:Color(0xFF94A3B8),fontSize:9))]))));
            }).toList()),
          ],
          const SizedBox(height:18),
          if(isCash)...[
            DropdownButtonFormField<String>(value:payoutMethod,decoration:const InputDecoration(labelText:'Payout account',border:OutlineInputBorder()),items:[
              if (_upiId.isNotEmpty) const DropdownMenuItem(value:'Saved UPI',child:Text('Saved Account • UPI')),
              const DropdownMenuItem(value:'New UPI',child:Text('New UPI')),
              if (_payoutAccount.isNotEmpty) const DropdownMenuItem(value:'Saved Bank',child:Text('Saved Account • Bank')),
              const DropdownMenuItem(value:'New Bank',child:Text('New Bank')),
            ],onChanged:(v)=>refresh(()=>payoutMethod=v??payoutMethod)),
            const SizedBox(height:10),
            if(payoutMethod=='Saved UPI')Text('Saved UPI: ${_upiId.isEmpty?'Not saved':_upiId}',style:const TextStyle(color:Color(0xFFCBD5E1))),
            if(payoutMethod=='New UPI')TextField(controller:upiC,decoration:const InputDecoration(labelText:'UPI ID',border:OutlineInputBorder())),
            if(payoutMethod=='Saved Bank')Text('Saved Bank: ${_payoutAccount.isEmpty?'Not saved': '••••${_payoutAccount.length>4?_payoutAccount.substring(_payoutAccount.length-4):_payoutAccount}'}',style:const TextStyle(color:Color(0xFFCBD5E1))),
            if(payoutMethod=='New Bank')...[
              TextField(controller:holderC,decoration:const InputDecoration(labelText:'Account Holder Name',border:OutlineInputBorder())),
              const SizedBox(height:8),TextField(controller:accountC,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Account Number',border:OutlineInputBorder())),
              const SizedBox(height:8),TextField(controller:ifscC,textCapitalization:TextCapitalization.characters,decoration:const InputDecoration(labelText:'IFSC',border:OutlineInputBorder())),
            ],
            SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Save as default',style:TextStyle(color:Colors.white)),value:saveDefault,onChanged:(v)=>refresh(()=>saveDefault=v)),
          ],
          if(isCode)Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFF0D141F),borderRadius:BorderRadius.circular(10)),child:const Text('Minimum redemption: 1,000 coins = ₹10. Google Play codes will be delivered privately in Rewards History or by Admin Bot DM. Codes are never written to public match/player nodes.',style:TextStyle(color:Color(0xFFCBD5E1),fontSize:12))),
          if(isBgmi)Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFF0D141F),borderRadius:BorderRadius.circular(10),border:Border.all(color:const Color(0xFF1D2F45))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('LOCKED BGMI DELIVERY ACCOUNT',style:TextStyle(color:Color(0xFF38BDF8),fontWeight:FontWeight.w900,fontSize:10)),
            const SizedBox(height:8),Text('BGMI Name: $_ign',style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold)),
            Text('BGMI ID: $_bgmiId',style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold)),
            const SizedBox(height:5),const Text('Submitted UC requests keep their original BGMI delivery snapshot. OCR cannot update this profile.',style:TextStyle(color:Color(0xFF94A3B8),fontSize:10)),
            Align(alignment:Alignment.centerRight,child:TextButton.icon(
              icon:const Icon(Icons.edit,size:16),label:const Text('Change ID'),
              onPressed:() async {
                final nameC=TextEditingController(text:_ign);
                final idC=TextEditingController(text:_bgmiId=='Not Set'?'':_bgmiId);
                final ok=await showDialog<bool>(context:context,builder:(d)=>AlertDialog(
                  title:const Text('Change BGMI Delivery ID'),
                  content:Column(mainAxisSize:MainAxisSize.min,children:[
                    TextField(controller:nameC,decoration:const InputDecoration(labelText:'BGMI Name')),
                    TextField(controller:idC,keyboardType:TextInputType.number,maxLength:11,decoration:const InputDecoration(labelText:'11-digit BGMI ID')),
                    const Text('Only future UC requests will use the updated ID. Submitted snapshots stay unchanged.',style:TextStyle(fontSize:11)),
                  ]),
                  actions:[
                    TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('Cancel')),
                    FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('Confirm & Save')),
                  ],
                ));
                if(ok==true){
                  final n=nameC.text.trim(),v=idC.text.trim();
                  final digitsOnly=v.isNotEmpty&&v.codeUnits.every((c)=>c>=48&&c<=57);
                  if(n.isEmpty||v.length!=11||!digitsOnly){_msg('Enter BGMI Name and exactly 11 digits.');}
                  else{
                    try{
                      final token=await _freshAdminToken();
                      final response=await http.patch(Uri.parse('$kDbUrl/users/${widget.uid}.json?auth=${Uri.encodeQueryComponent(token)}'),body:jsonEncode({'ign':n,'bgmiId':v})).timeout(const Duration(seconds:20));
                      if(response.statusCode<200||response.statusCode>=300)throw Exception('HTTP ${response.statusCode}');
                      if(mounted){setState(()=>{_ign=n,_bgmiId=v});_msg('BGMI delivery ID updated for future UC requests.');}
                    }catch(e){_msg('Could not update BGMI ID: $e');}
                  }
                }
                nameC.dispose();idC.dispose();
              },
            )),
          ])),
          const SizedBox(height:16),
          Text(isCode?'Redeem cost: $selected coins (₹$cost value)':isBgmi?'Selected: ${bgmiPackData[selected]!['uc']} UC + ${bgmiPackData[selected]!['bonus']} Bonus UC • ₹$selected':'Cash payout amount: ₹$selected',style:const TextStyle(color:Color(0xFF10B981),fontWeight:FontWeight.w900)),
          const SizedBox(height:10),
          SizedBox(height:48,child:ElevatedButton(
            style:ElevatedButton.styleFrom(backgroundColor:const Color(0xFF10B981),foregroundColor:Colors.black),
            onPressed:!enough||submitting?null:()async{
              String payoutType=isCash?(payoutMethod.endsWith('UPI')?'UPI':'BANK'):type;
              final upi=payoutMethod=='New UPI'?upiC.text.trim():_upiId.trim();
              final holder=payoutMethod=='New Bank'?holderC.text.trim():_payoutHolder.trim();
              final account=payoutMethod=='New Bank'?accountC.text.trim():_payoutAccount.trim();
              final ifsc=(payoutMethod=='New Bank'?ifscC.text.trim():_payoutIfsc.trim()).toUpperCase();
              if(isCash&&(selected<50||selected>_wallet))return _msg('Cash amount ₹50 se kam ya available wallet balance se zyada nahi ho sakta.');
              if(isCash&&payoutType=='UPI'&&(upi.isEmpty||!upi.contains('@')))return _msg('Valid UPI ID required.');
              if(isCash&&payoutType=='BANK'&&(holder.isEmpty||account.isEmpty||ifsc.length<8))return _msg('Complete valid bank details.');
              if(isBgmi&&(_bgmiId.trim().isEmpty||!RegExp(r'^\\d{10,11}$').hasMatch(_bgmiId.trim())||_ign.trim().isEmpty||_bgmiId=='Not Set'))return _msg('Profile mein valid BGMI Name aur 10/11 digit BGMI ID set karein.');
              refresh(()=>submitting=true);
              try{
                final now=DateTime.now().millisecondsSinceEpoch;
                if(isCode && pendingCoinRedeemAmount!=null && pendingCoinRedeemAmount!=selected)throw Exception('Pehle previous redeem amount retry karo.');
                if(isCode){pendingCoinRedeemAmount=selected;coinRedeemRequestId??=DateTime.now().microsecondsSinceEpoch.toString();}
                final id=isCode?coinRedeemRequestId!:DateTime.now().microsecondsSinceEpoch.toString();
                final isCoinRedeem=isCode,amountInRupees=isCode?selected~/100:selected;
                final payoutSnapshot=<String,dynamic>{
                  'type':payoutType,'upiId':payoutType=='UPI'?upi:'',
                  'holderName':payoutType=='BANK'?holder:'','accountNumber':payoutType=='BANK'?account:'',
                  'ifsc':payoutType=='BANK'?ifsc:'','bgmiId':isBgmi?_bgmiId.trim():'',
                  'bgmiName':isBgmi?_ign.trim():'','submittedAt':now,'snapshotVersion':1,
                  'packValue':selected,'currency':isCode?'COINS':'INR',
                  'uc':isBgmi?bgmiPackData[selected]!['uc']:0,
                  'bonusUc':isBgmi?bgmiPackData[selected]!['bonus']:0,
                  'packLabel':isBgmi?'${bgmiPackData[selected]!['uc']} UC + ${bgmiPackData[selected]!['bonus']} Bonus UC • ₹$selected':isCode?'$selected Coins':'Custom Cash ₹$selected',
                };
                if(isCoinRedeem){
                  final token=await _freshAdminToken();
                  final response=await http.post(Uri.parse('https://sk-esports-reward-api.sahidkhanmewati02.workers.dev/coins/redeem'),headers:{'Authorization':'Bearer $token','Content-Type':'application/json'},body:jsonEncode({'amount':selected,'requestId':id,'snapshot':payoutSnapshot,'ign':_ign})).timeout(const Duration(seconds:25));
                  if(response.statusCode!=200)throw Exception('Redeem pending or failed. Retry the same request (HTTP ${response.statusCode}).');
                  coinRedeemRequestId=null;pendingCoinRedeemAmount=null;
                  await _sync();
                  if(screenContext.mounted){Navigator.pop(screenContext);_msg('Redeem request submitted. Code will be delivered privately after approval.');}
                  return;
                }
                final balanceRes=await http.get(Uri.parse('$kDbUrl/users/${widget.uid}/${isCoinRedeem?'coins':'wallet'}.json?auth=${widget.token}')).timeout(const Duration(seconds:15));
                if(balanceRes.statusCode!=200)throw Exception('Wallet balance fetch failed');
                final freshBalance=_num(jsonDecode(balanceRes.body));
                final debit=isCoinRedeem?selected:selected;
                if(freshBalance<debit)throw Exception(isCoinRedeem?'Not enough coins':'Not enough cash balance');
                final request=<String,dynamic>{
                  'uid':widget.uid,'ign':_ign,'amt':amountInRupees,'status':'PENDING',
                  'walletDebited':!isCoinRedeem,'coinsDebited':isCoinRedeem?selected:0,
                  'txnId':id,'createdAt':now,'submittedAt':now,'type':payoutType,
                  'productType':type,'payoutSnapshot':payoutSnapshot,
                  'deliveryPolicy':isCode?'PRIVATE_USER_REWARDS_HISTORY_OR_ADMIN_BOT_DM':isBgmi?'BGMI_ID_NAME_IMMUTABLE_SNAPSHOT':'MANUAL_PAYOUT',
                };
                if(isCash)request.addAll({'payout':payoutSnapshot,'upi':payoutSnapshot['upiId'],'holderName':payoutSnapshot['holderName'],'accountNumber':payoutSnapshot['accountNumber'],'ifsc':payoutSnapshot['ifsc']});
                final path=isCash?'withdrawals/$id':'redeemRequests/$id';
                final txn=<String,dynamic>{'title':isCode?'Google Play Code Request':isBgmi?'BGMI UC Request':'Cash Payout Request','sub':isCode?'$selected coins • Private code delivery pending':isBgmi?'BGMI UC • Delivery pending':'$payoutType • Pending approval','amt':amountInRupees,'coinAmount':isCoinRedeem?selected:0,'status':'DEBITED','createdAt':now,'requestId':id,'requestType':payoutType};
                final patch=<String,dynamic>{
                  'users/${widget.uid}/${isCoinRedeem?'coins':'wallet'}':freshBalance-debit,
                  'users/${widget.uid}/txns/$id':txn,path:request,
                };
                if(isCash&&saveDefault&&(payoutMethod=='New UPI'||payoutMethod=='New Bank')){
                  patch['users/${widget.uid}/payoutType']=payoutType;
                  patch['users/${widget.uid}/upiId']=payoutType=='UPI'?upi:_upiId;
                  patch['users/${widget.uid}/payoutHolder']=payoutType=='BANK'?holder:'';
                  patch['users/${widget.uid}/payoutAccount']=payoutType=='BANK'?account:'';
                  patch['users/${widget.uid}/payoutIfsc']=payoutType=='BANK'?ifsc:'';
                }
                final save=await http.patch(Uri.parse('$kDbUrl/.json?auth=${widget.token}'),body:jsonEncode(patch)).timeout(const Duration(seconds:20));
                if(save.statusCode<200||save.statusCode>=300)throw Exception('Request save failed HTTP ${save.statusCode}');
                if(mounted)setState(()=>isCoinRedeem?_coins=freshBalance-debit:_wallet=freshBalance-debit);
                if(screenContext.mounted){Navigator.pop(screenContext);_msg(isCode?'Redeem request submitted. Code will be delivered privately after approval.':'Request submitted successfully.');}
              }catch(e){refresh(()=>submitting=false);_msg('Request failed: $e');}
            },
            child:Text(submitting?'SUBMITTING...':isCode?'REDEEM PRIVATELY':isBgmi?'REQUEST UC':'SUBMIT PAYOUT',style:const TextStyle(fontWeight:FontWeight.w900)),
          )),
          if(!enough)const Padding(padding:EdgeInsets.only(top:8),child:Text('Insufficient balance for this pack.',style:TextStyle(color:Colors.redAccent,fontSize:11))),
        ])),
      );
    })));
  }

  void _editRoom(Map m) {
    final idC = TextEditingController(text: '${m['rId']}'),
        passC = TextEditingController(text: '${m['rPass']}');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Room ID & Pass', style: TextStyle(fontSize: 15)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: idC, decoration: const InputDecoration(labelText: 'Room ID', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: passC, decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B)),
            onPressed: () async {
              final roomId = idC.text.trim(), roomPass = passC.text.trim();
              final res = await http.patch(Uri.parse('$kDbUrl/matches/${m['id']}.json?auth=${widget.token}'), body: jsonEncode({'rId': roomId, 'rPass': roomPass}));
              if (res.statusCode < 200 || res.statusCode >= 300) return _msg('Room save nahi hua (HTTP ${res.statusCode}).');
              if (mounted) setState(() { m['rId'] = roomId; m['rPass'] = roomPass; });
              if (ctx.mounted) Navigator.pop(ctx);
              _msg('Room ID & Password updated!');
            },
            child: const Text('Save', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

    void _addMatch() {
    if (!_can('matches_manage')) {
      _msg('Match publish karne ki permission nahi hai.');
      return;
    }
    final tC = TextEditingController(),
        mapC = TextEditingController(text: 'Erangel'),
        modeC = TextEditingController(text: 'SOLO'),
        feeC = TextEditingController(text: '30'),
        killC = TextEditingController(text: '20'),
        winC = TextEditingController(text: '175'),
        startC = TextEditingController(text: _dateTimeInput(DateTime.now().add(const Duration(hours: 1)))),
        roomC = TextEditingController(text: _dateTimeInput(DateTime.now().add(const Duration(minutes: 45))));
    var publishing = false;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create New Match', style: TextStyle(fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: tC, decoration: const InputDecoration(labelText: 'Title')),
            TextField(controller: mapC, decoration: const InputDecoration(labelText: 'Map (Erangel/Miramar/Vikendi/Livik)')),
            TextField(controller: modeC, decoration: const InputDecoration(labelText: 'Mode (SOLO/DUO/SQUAD)')),
            TextField(controller: startC, readOnly: true, onTap: () => _pickDateTime(startC), decoration: const InputDecoration(labelText: 'Match Date & Time', suffixIcon: Icon(Icons.calendar_month))),
            const Padding(padding: EdgeInsets.symmetric(vertical: 4), child: Text('Registration auto-close selected match date & time par hoga.', style: TextStyle(fontSize: 11, color: Colors.amber))),
            TextField(controller: roomC, readOnly: true, onTap: () => _pickDateTime(roomC), decoration: const InputDecoration(labelText: 'Room ID Release Date & Time', suffixIcon: Icon(Icons.schedule))),
            TextField(controller: feeC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Entry Fee')),
            TextField(controller: killC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Per Kill')),
            TextField(controller: winC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Chicken Dinner Prize')),
          ]),
        ),
        actions: [
          TextButton(onPressed: publishing ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981)),
            onPressed: publishing ? null : () async {
              if (tC.text.trim().isEmpty) {
                _msg('Match title enter karein.');
                return;
              }
              DateTime? parseTime(String v) => DateTime.tryParse(v.trim().replaceFirst(' ', 'T'));
              final st = parseTime(startC.text), rm = parseTime(roomC.text);
              if (st == null || rm == null) {
                _msg('Calendar se match date/time aur room release select karein.');
                return;
              }
              publishing = true;
              if (ctx.mounted) (ctx as Element).markNeedsBuild();
              try {
                final sessionToken = await _freshAdminToken();
                final now = DateTime.now().millisecondsSinceEpoch;
                final matchData = <String, dynamic>{
                  'title': tC.text.trim(),
                  'map': mapC.text.trim(),
                  'mode': modeC.text.trim().toUpperCase(),
                  'time': _smartMatchTime({'startAt': st.millisecondsSinceEpoch}),
                  'startAt': st.millisecondsSinceEpoch,
                  'createdAt': now,
                  'closeAt': st.millisecondsSinceEpoch,
                  'roomReleaseAt': rm.millisecondsSinceEpoch,
                  'hold': false,
                  'status': 'OPEN',
                  'fee': _num(feeC.text),
                  'kill': _num(killC.text),
                  'win': _num(winC.text),
                  'slots': (mapC.text.trim().toLowerCase().contains('livik') ? 52 : 100) ~/
                      (modeC.text.trim().toUpperCase().contains('SQUAD') ? 4 :
                       (modeC.text.trim().toUpperCase().contains('DUO') ? 2 : 1)),
                  'joined': 0,
                  'rId': '15 min before match',
                  'rPass': '****',
                };
                final created = await http.post(
                  Uri.parse('$kDbUrl/matches.json?auth=$sessionToken'),
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode(matchData),
                ).timeout(const Duration(seconds: 25));
                if (created.statusCode < 200 || created.statusCode >= 300) {
                  String reason = created.body;
                  try {
                    final decodedError = jsonDecode(created.body);
                    if (decodedError is Map && decodedError['error'] != null) reason = decodedError['error'].toString();
                  } catch (_) {}
                  throw Exception('Firebase match save reject (HTTP ${created.statusCode}): $reason');
                }
                final decoded = jsonDecode(created.body);
                final key = decoded is Map ? decoded['name']?.toString() : null;
                if (key == null || key.isEmpty) {
                  throw Exception('Firebase ne match ID return nahi ki. Save verify nahi hua.');
                }
                var hisaabWarning = '';
                if (isSuperAdmin) {
                  try {
                    final fresh = {
                      'title': tC.text.trim(),
                      'collection': 0,
                      'prizeSent': 0,
                      'settled': false,
                      'status': 'OPEN',
                      'updatedAt': DateTime.now().millisecondsSinceEpoch,
                    };
                    final h = await http.put(
                      Uri.parse('$kDbUrl/match_hisaab/$key.json?auth=$sessionToken'),
                      headers: {'Content-Type': 'application/json'},
                      body: jsonEncode(fresh),
                    ).timeout(const Duration(seconds: 20));
                    if (h.statusCode < 200 || h.statusCode >= 300) {
                      hisaabWarning = ' Match publish ho gaya, lekin match hisaab create nahi hua (HTTP ${h.statusCode}).';
                    }
                  } catch (e) {
                    hisaabWarning = ' Match publish ho gaya, lekin match hisaab create nahi hua: $e';
                  }
                }
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  _msg('Match successfully publish ho gaya! ID: $key.$hisaabWarning');
                  await _sync();
                }
              } catch (e) {
                publishing = false;
                if (ctx.mounted) (ctx as Element).markNeedsBuild();
                if (mounted) _msg(e.toString().replaceFirst('Exception: ', ''));
              }
            },
            child: const Text('Publish', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _addManualBalance(Map u) {
    if (!isSuperAdmin) return _msg('Add Balance ka access sirf Super Admin ko hai.');
    final amountC = TextEditingController();
    final reasonC = TextEditingController(text: 'Manual Bonus / Refund');
    final uid = (u['uid'] ?? '').toString();
    if (uid.isEmpty) return _msg('Player UID nahi mila.');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add Balance • ${u['ign'] ?? 'Player'}', style: const TextStyle(fontSize: 15)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Current balance: ₹${_num(u['wallet'])}', style: const TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold)),
          TextField(controller: amountC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Add Amount (₹)')),
          TextField(controller: reasonC, decoration: const InputDecoration(labelText: 'Reason (Bonus / Refund / Test)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981)),
            onPressed: () async {
              if (!isSuperAdmin) return _msg('Add Balance ka access sirf Super Admin ko hai.');
              final amount = _num(amountC.text.trim());
              final reason = reasonC.text.trim();
              if (amount <= 0 || reason.isEmpty) return _msg('Valid amount aur reason dalein.');
              Navigator.pop(ctx);
              try {
                final latest = await http.get(Uri.parse('$kDbUrl/users/$uid.json?auth=${widget.token}'));
                if (latest.statusCode != 200 || latest.body == 'null') throw Exception('Player account nahi mila.');
                final player = jsonDecode(latest.body) as Map;
                final oldBalance = _num(player['wallet']);
                final newBalance = oldBalance + amount;
                await _saveTxn(uid, newBalance, reason, 'Manual credit by SK ESPORTS Admin', amount, 'CREDITED');
                _msg('₹$amount ${u['ign'] ?? 'Player'} ke wallet mein add ho gaye.');
                await _sync();
              } catch (e) {
                _msg(e.toString().replaceAll('Exception: ', ''));
              }
            },
            child: const Text('Add Balance', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
  void _sendPrize(Map u, {Map? match}) {
    if (!isSuperAdmin) return _msg('Prize bhejne ka access sirf Super Admin ko hai.');
    final amtC = TextEditingController(), noteC = TextEditingController(text: 'Winning Prize');
    final uid = (u['uid'] ?? '').toString().trim();
    if (uid.isEmpty) return _msg('Recipient UID nahi mila.');
    final eligible = match != null
        ? <Map>[if (match['players'] is Map && (match['players'] as Map).containsKey(uid)) match]
        : _matches.where((m) => m is Map && m['players'] is Map && (m['players'] as Map).containsKey(uid)).cast<Map>().toList();
    if (eligible.isEmpty) return _msg('Is exact player/team UID ka selected match roster mein nahi mila.');
    String selectedId = eligible.first['id'].toString();
    final boundMatchId = match?['id']?.toString();
    final roster = match != null && match['players'] is Map ? (match['players'] as Map)[uid] : null;
    final rosterIgn = roster is Map ? (roster['ign'] ?? u['ign'] ?? 'Player').toString() : (u['ign'] ?? 'Player').toString();
    final slot = roster is Map ? _num(roster['slotNumber']) : 0;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDialogState) => AlertDialog(
        title: Text('Send Prize to $rosterIgn${slot > 0 ? ' • Slot #$slot' : ''}', style: const TextStyle(fontSize: 15)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            value: selectedId,
            decoration: const InputDecoration(labelText: 'Select Match'),
            items: eligible.map((m) => DropdownMenuItem<String>(value: m['id'].toString(), child: Text((m['title'] ?? 'Match').toString(), overflow: TextOverflow.ellipsis))).toList(),
            onChanged: boundMatchId != null ? null : (v) { if (v != null) setDialogState(() => selectedId = v); },
          ),
          Text('Recipient UID: $uid', style: const TextStyle(fontSize: 10, color: Colors.grey)),
          TextField(controller: amtC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (₹)')),
          TextField(controller: noteC, decoration: const InputDecoration(labelText: 'Reason')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B)),
            onPressed: () async {
              if (!isSuperAdmin) return _msg('Prize bhejne ka access sirf Super Admin ko hai.');
              final add = _num(amtC.text);
              if (add <= 0) return _msg('Valid prize amount dalein.');
              final chosen = eligible.firstWhere((m) => m['id'].toString() == selectedId);
              if (boundMatchId != null && chosen['id'].toString() != boundMatchId) return _msg('Selected match binding mismatch. Dobara Players list kholein.');
              final selectedRoster = chosen['players'] is Map ? (chosen['players'] as Map)[uid] : null;
              if (selectedRoster is! Map) return _msg('Is match mein ye exact UID ab joined nahi hai.');
              Navigator.pop(ctx);
              try {
                final latest = await http.get(Uri.parse('$kDbUrl/users/$uid.json?auth=${widget.token}'));
                if (latest.statusCode != 200 || latest.body == 'null') throw Exception('Selected recipient account nahi mila.');
                final latestUser = jsonDecode(latest.body) as Map;
                final bal = _num(latestUser['wallet']) + add;
                final exactIgn = (selectedRoster['ign'] ?? latestUser['ign'] ?? 'Player').toString();
                await _saveTxn(uid, bal, noteC.text.trim(), 'SK ESPORTS Admin • ${chosen['title']} • $exactIgn', add, 'CREDITED');
                await _addMatchPrize(selectedId, chosen['title'].toString(), add);
                if (mounted) {
                  setState(() {
                    final userIndex = _users.indexWhere((x) => (x['uid'] ?? '').toString() == uid);
                    if (userIndex >= 0) _users[userIndex] = {..._users[userIndex], 'wallet': bal};
                  });
                  _msg('₹$add prize $exactIgn (UID matched) ke wallet mein credit ho gaya.');
                }
              } catch (e) { _msg(e.toString().replaceAll('Exception: ', '')); }
            },
            child: const Text('Send', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        ],
      )),
    );
  }
  void _showPlayers(Map m) {
    final pMap = m['players'] is Map ? m['players'] as Map : {};
    final originalEntries = pMap.entries.toList();
    final originalPositions = <String, int>{for (var i = 0; i < originalEntries.length; i++) originalEntries[i].key.toString(): i + 1};
    final list = originalEntries..sort((a, b) {
      final ap = a.value is Map ? _num((a.value as Map)['slotNumber']) : 0;
      final bp = b.value is Map ? _num((b.value as Map)['slotNumber']) : 0;
      final aSlot = ap > 0 ? ap : (originalPositions[a.key.toString()] ?? 0);
      final bSlot = bp > 0 ? bp : (originalPositions[b.key.toString()] ?? 0);
      return aSlot.compareTo(bSlot);
    });
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Players (${list.length}/${m['slots']})', style: const TextStyle(fontSize: 15)),
        content: SizedBox(
          width: double.maxFinite,
          child: list.isEmpty
              ? const Text('Abhi kisi ne join nahi kiya hai.')
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final uid = list[i].key.toString();
                    final p = list[i].value is Map ? list[i].value as Map : {};
                    final u = _users.firstWhere(
                      (x) => x['uid'] == uid,
                      orElse: () => {'uid': uid, 'ign': p['ign'] ?? 'Player', 'wallet': 0},
                    );
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Slot #${_num(p['slotNumber']) > 0 ? p['slotNumber'] : i + 1} • ${p['ign'] ?? u['ign'] ?? 'Player'}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      subtitle: Text(
                        p['members'] is List
                          ? (p['members'] as List).asMap().entries.map((e) => '${e.key + 1}. ${(e.value as Map)['ign'] ?? '-'} • ID: ${(e.value as Map)['bgmiId'] ?? '-'}').join('\n')
                          : 'ID: ${p['bgmiId'] ?? '-'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: isSuperAdmin ? ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), padding: const EdgeInsets.symmetric(horizontal: 10)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _sendPrize({'uid': uid, 'ign': p['ign'] ?? u['ign'] ?? 'Player'}, match: m);
                        },
                        child: const Text('Send Prize', style: TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.bold)),
                      ) : null,
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  void _showPaymentSettingsDialog() {
    if (!isSuperAdmin) {
      _msg('UPI ID aur QR Code sirf Super Admin change kar sakta hai.');
      return;
    }
    if (!isSuperAdmin) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('PAYMENT METHOD / UPI DETAILS', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: _upiC, decoration: const InputDecoration(labelText: 'Your UPI ID (Auto QR)', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: _qrC, decoration: const InputDecoration(labelText: 'Custom QR Image URL (Optional)', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), minimumSize: const Size.fromHeight(42)),
                onPressed: () async {
                  _upiId = _upiC.text.trim();
                  _qrUrl = _qrC.text.trim();
                  final res = await http.patch(Uri.parse('$kDbUrl/config.json?auth=${widget.token}'), body: jsonEncode({'upiId': _upiId, 'qrUrl': _qrUrl}));
                  if (res.statusCode < 200 || res.statusCode >= 300) return _msg('Payment details save nahi hue.');
                  _msg('New Payment QR Live!');
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) setState(() {});
                },
                child: const Text('Update QR Live', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
              ),
            ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  Widget build(BuildContext context) {
    final showPromo = _promoSlides.isNotEmpty;
    final showAutoAd = _bannerEnabled && _autoBannerAdEnabled && _adsterraBannerCode.trim().isNotEmpty;
    final showBanner = showPromo;
    // Restore Super Admin dashboard shortcuts above Matches; Co-Admin tools stay in Admin tab.
    final showSuperAdminShortcuts = false;
    final leadingItems = (showBanner ? 1 : 0) + (showSuperAdminShortcuts ? 1 : 0);
    final visibleMatches = _matches.where((match) {
      final mode = (match['mode'] ?? '').toString().toLowerCase();
      if (_matchFilter == 'Squad') return mode.contains('squad');
      if (_matchFilter == 'Duo') return mode.contains('duo');
      if (_matchFilter == 'TDM') return mode.contains('tdm');
      if (_matchFilter == 'Free') return _num(match['fee']) == 0 || mode.contains('free');
      return true;
    }).toList();
    final pages = [
      Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 7), child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: Container(key: ValueKey(_clock.second ~/ 3), width: double.infinity, padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF123B35), Color(0xFF131E2E), Color(0xFF17243A)]), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF1D4B45))),
            child: Row(children: [const Icon(Icons.sports_esports, color: Color(0xFFF59E0B), size: 30), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(['PLAY • COMPETE • WIN','ZERO-AD ROOM ACCESS','WELCOME TO SK ESPORTS'][(_clock.second ~/ 3) % 3], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .6)),
              const SizedBox(height: 4), const Text('BGMI CUSTOM LOBBIES', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10, letterSpacing: 1.1)),
            ]))]),
          ),
        )),
        SizedBox(height: 43, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: ['All','Squad','Duo','TDM','Free'].map((filter) => Padding(padding: const EdgeInsets.only(right: 7), child: ChoiceChip(
          label: Text(filter == 'All' ? 'All Lobbies' : filter == 'Free' ? 'Free Scrims' : filter), selected: _matchFilter == filter,
          onSelected: (_) => setState(() => _matchFilter = filter), selectedColor: const Color(0xFF10B981).withOpacity(.18), backgroundColor: const Color(0xFF0D141F),
          side: BorderSide(color: _matchFilter == filter ? const Color(0xFF10B981) : const Color(0xFF1D2F45)),
          labelStyle: TextStyle(color: _matchFilter == filter ? const Color(0xFF10B981) : const Color(0xFF94A3B8), fontSize: 11, fontWeight: FontWeight.bold),
        ))).toList())),
        Expanded(child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: visibleMatches.length + leadingItems,
        itemBuilder: (_, i) {
          if (showPromo && i == 0) {
            return _PromoCarousel(slides:_promoSlides,auto:_promoAutoSlide);
          }
          final m = visibleMatches[i - leadingItems],
              joined = m['isJoined'] == true,
              isFull = _matchPlayerCount(m) >= _num(m['slots']),
              closed = _matchClosed(m),
              prizeConfig = m['prizeConfig'],
              rankPool = _num(prizeConfig is Map ? prizeConfig['rankPool'] : 0),
              rankSplitRaw = prizeConfig is Map ? prizeConfig['rankSplit'] : null,
              rankSplit = rankSplitRaw is List && rankSplitRaw.length >= 3 ? rankSplitRaw : const [0.50, 0.30, 0.20],
              rank1 = (rankPool * (double.tryParse('${rankSplit[0]}') ?? 0.50)).floor(),
              rank2 = (rankPool * (double.tryParse('${rankSplit[1]}') ?? 0.30)).floor(),
              rank3 = (rankPool * (double.tryParse('${rankSplit[2]}') ?? 0.20)).floor();
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${m['title']} (${m['map']} • ${m['mode']})', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
                  const SizedBox(width: 8),
                  Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: (closed || _isMatchCompleted(m) ? const Color(0xFF64748B) : const Color(0xFF10B981)).withOpacity(.15), borderRadius: BorderRadius.circular(20)), child: Text(_isMatchCompleted(m) ? 'COMPLETED' : (closed ? 'CLOSED' : 'OPEN'), style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: _isMatchCompleted(m) || closed ? const Color(0xFF94A3B8) : const Color(0xFF10B981)))),
                ]),
                const SizedBox(height: 5),
                Text(_smartMatchTime(m), style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child:_compactMatchStat('POOL','₹${m['prize'] ?? m['prizePool'] ?? 0}',const Color(0xFFF59E0B))),
                  Expanded(child:_compactMatchStat('KILL','₹${m['kill'] ?? 0}',const Color(0xFF10B981))),
                  Expanded(child:_compactMatchStat('ENTRY','₹${m['fee'] ?? m['entryFee'] ?? 0}',const Color(0xFF94A3B8))),
                  Expanded(child:_compactMatchStat('WIN','₹${m['winnerBonus'] ?? m['win'] ?? 0}',const Color(0xFF38BDF8))),
                ]),
                const SizedBox(height: 2),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(color: const Color(0xFF131E2E), borderRadius: BorderRadius.circular(8)),
                  child: Row(children: [
                    const Text('TOP 3 BONUS', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: .5)),
                    const SizedBox(width: 8),
                    Expanded(child: _compactMatchStat('#1', '₹$rank1 bonus', const Color(0xFFF59E0B))),
                    Expanded(child: _compactMatchStat('#2', '₹$rank2 bonus', const Color(0xFFCBD5E1))),
                    Expanded(child: _compactMatchStat('#3', '₹$rank3 bonus', const Color(0xFFCD7F32))),
                  ]),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Text('${_matchPlayerCount(m)}/${m['slots']} slots', style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 8),
                      InkWell(onTap:()=>_showPlayers(m), child: const Text('Players', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 10, fontWeight: FontWeight.w800))),
                    ]),
                    const SizedBox(height: 5),
                    ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(minHeight: 5, value: _num(m['slots']) <= 0 ? 0 : (_matchPlayerCount(m) / _num(m['slots'])).clamp(0.0, 1.0), backgroundColor: const Color(0xFF1D2F45), valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF10B981)))),
                    if (joined && _slotNumberFor(m, widget.uid) > 0) Padding(padding: const EdgeInsets.only(top: 3), child: Text('YOUR SLOT #${_slotNumberFor(m, widget.uid)}', style: const TextStyle(color: Color(0xFF10B981), fontSize: 9, fontWeight: FontWeight.bold))),
                  ])),
                  const SizedBox(width: 10),
                  ElevatedButton(style: ElevatedButton.styleFrom(minimumSize: const Size(76, 38), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), backgroundColor: joined ? const Color(0xFF10B981) : const Color(0xFFF59E0B), foregroundColor: Colors.black), onPressed: (joined || isFull || closed || _isMatchCompleted(m)) ? null : () => _startJoinAd(m), child: Text(joined ? 'JOINED' : (closed ? 'CLOSED' : (isFull ? 'FULL' : ((_num(m['fee']) == 0 || (m['mode'] ?? '').toString().toLowerCase().contains('free')) ? (_num(m['requiredAds'] ?? _adLimits['freeScrimAdsRequired']).toInt().clamp(0, 20) == 0 ? 'JOIN FREE' : 'WATCH ${_num(m['requiredAds'] ?? _adLimits['freeScrimAdsRequired']).toInt().clamp(0, 20)} ADS & JOIN') : 'JOIN ₹${m['fee']}'))), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11))),
                ]),
              ]),
            ),
          );
        },
        )),
        if (showAutoAd)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: Center(
                child: SizedBox(width: 320, height: 50,
                  child: AdsterraBanner(code: _adsterraBannerCode)),
              ),
            ),
          ),
      ]),
      _walletPage(),
      ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF132A2A), Color(0xFF0D141F)]), borderRadius: BorderRadius.circular(17), border: Border.all(color: const Color(0xFF1D4B45))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 54, height: 54, decoration: BoxDecoration(color: const Color(0xFF10B981).withOpacity(.15), borderRadius: BorderRadius.circular(16)), child: const Icon(Icons.person, color: Color(0xFF10B981), size: 30)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_ign, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4), const Text('LVL 30+ • VERIFIED PLAYER', style: TextStyle(color: Color(0xFF10B981), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .5)),
              ])),
              IconButton(onPressed: _editPlayerProfile, icon: const Icon(Icons.edit_outlined, color: Color(0xFFF59E0B)), tooltip: 'Edit Profile & BGMI ID'),
            ]),
            const Divider(color: Color(0xFF1D2F45), height: 22),
            _profileLine('REAL NAME',_realName.isEmpty?'Not Set':_realName,Icons.person_outline),
            const SizedBox(height:9),_profileLine('BGMI NAME',_ign,Icons.badge_outlined),
            const SizedBox(height:9),_profileLine('BGMI ID',_bgmiId,Icons.sports_esports),
            const SizedBox(height:9),_profileLine('GENDER',_gender,Icons.wc),
            const SizedBox(height:9),_profileLine('PAYOUT',_payoutType=='BANK'?'Bank account saved':(_upiId.isEmpty?'Not Set':_upiId),Icons.account_balance),
            const SizedBox(height: 9), _profileLine('EMAIL', widget.email, Icons.mail_outline),
            const SizedBox(height: 9), _profileLine('ACCOUNT', isSuperAdmin ? 'SUPER ADMIN' : (_isCoAdmin ? 'CO-ADMIN' : 'PLAYER'), Icons.verified_user_outlined),
          ]),
        ),

        Card(child: Padding(padding: const EdgeInsets.all(14), child: Text('RULES:\n$_rulesText'))),
        ..._aboutLinks.map((link) => Padding(padding: const EdgeInsets.only(bottom: 7), child: OutlinedButton.icon(onPressed: () async { final uri = Uri.tryParse(link['url'].toString()); if (uri != null && !await launchUrl(uri, mode: LaunchMode.externalApplication)) { await Clipboard.setData(ClipboardData(text: link['url'].toString())); _msg('Link copied!'); } }, icon: const Icon(Icons.open_in_new), label: Text(link['label'].toString())))),
                OutlinedButton(
          onPressed: () async {
            await (await SharedPreferences.getInstance()).clear();
            if (!context.mounted) return;
            Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const AuthScreen()));
          },
          child: const Text('Logout', style: TextStyle(color: Colors.redAccent)),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final uri = Uri.parse('https://skplaystudio.github.io/sk-play-studio/privacy.html');
                  try {
                    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
                    if (!opened && mounted) _msg('Privacy Policy browser mein open nahi hua.');
                  } catch (_) {
                    if (mounted) _msg('Privacy Policy open nahi ho paya. Please try again.');
                  }
                },
                icon: const Icon(Icons.privacy_tip_outlined, size: 16),
                label: const Text('Privacy Policy', maxLines: 1, overflow: TextOverflow.ellipsis),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF10B981),
                  side: const BorderSide(color: Color(0xFF1D2F45)),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final uri = Uri.parse('https://skplaystudio.github.io/sk-play-studio/terms.html');
                  try {
                    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
                    if (!opened && mounted) _msg('Terms & Conditions browser mein open nahi hua.');
                  } catch (_) {
                    if (mounted) _msg('Terms & Conditions open nahi ho paya. Please try again.');
                  }
                },
                icon: const Icon(Icons.description_outlined, size: 16),
                label: const Text('Terms & Conditions', maxLines: 1, overflow: TextOverflow.ellipsis),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF38BDF8),
                  side: const BorderSide(color: Color(0xFF1D2F45)),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                ),
              ),
            ),
          ],
        ),

      ]),
      _chatPage(),
      if (isAdmin)
        ListView(padding: const EdgeInsets.all(14), children: [
          if (_isCoAdmin) ...[
            const Text('CO-ADMIN CONTROL PANEL', style: TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 10),
            _adminQuickActions(),
            if (_permissionLoadError.isNotEmpty)
              Card(color: Colors.red.withOpacity(0.10), child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(_permissionLoadError, style: const TextStyle(color: Colors.redAccent)),
              )),
            if (!_permissionLabels.keys.any(_can))
              Card(child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Abhi app mein koi Co-Admin permission active load nahi hui.', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 5),
                  Text('Loaded permissions: ${_adminPermissions.entries.where((e) => e.value == true).map((e) => e.key).join(', ')}. Super Admin panel mein switches save karke yahan Reload Permissions dabao.', style: const TextStyle(color: Colors.grey, fontSize: 12)),
                  Align(alignment: Alignment.centerRight, child: TextButton.icon(
                    onPressed: () async { await _sync(); },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reload Permissions'),
                  )),
                ]),
              )),
            if (_can('voting_view') || _can('matches_view')) const Text('Admin Picks and player results are available from each match card.', style: TextStyle(color: Colors.grey, fontSize: 12)),
            const Divider(),
          ],
          if (isSuperAdmin) ...[

          ],
          if (isSuperAdmin) Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('REFERRAL BONUS SETTINGS', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFF59E0B))),
                const SizedBox(height: 8),
                TextField(controller: _referralBonusController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Invite bonus coins (first coin earned by referred friend)')),
                const SizedBox(height: 12),
                const Text('REWARDED AD LIMITS', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFF59E0B))),
                const SizedBox(height: 8),
                TextField(controller: _watchCapController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Watch & Earn daily cap (reset 5:00 AM IST)')),
                const SizedBox(height: 6),
                TextField(controller: _freeScrimRequiredController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Free Scrim rewarded ads required per match')),
                const SizedBox(height: 6),
                const Text('Official Channel CLAIM ads are unlimited and do not use either counter.', style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
                const SizedBox(height: 12),
                const Text('OFFICIAL CHANNEL TASKS', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF38BDF8))),
                const SizedBox(height: 8),
                ...const [
                  {'key': 'telegram', 'label': 'Telegram'},
                  {'key': 'youtube', 'label': 'YouTube'},
                  {'key': 'instagram', 'label': 'Instagram'},
                ].map((item) {
                  final key = item['key']!;
                  final fields = _channelTaskControllers[key]!;
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${item['label']} Task ON / OFF'),
                      value: _channelTaskEnabled[key] == true,
                      onChanged: (value) => setState(() => _channelTaskEnabled[key] = value),
                    ),
                    TextField(controller: fields['title'], decoration: InputDecoration(labelText: '${item['label']} Task Title')),
                    const SizedBox(height: 6),
                    TextField(controller: fields['subtitle'], decoration: const InputDecoration(labelText: 'Subtitle')),
                    const SizedBox(height: 6),
                    TextField(controller: fields['url'], keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'HTTPS Task URL')),
                    const SizedBox(height: 6),
                    TextField(controller: fields['coins'], keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Reward Coins')),
                    const Divider(height: 18),
                  ]);
                }),
                const Text('Coins credit only after Unity server-side verification. Client ad completion alone never adds coins.', style: TextStyle(fontSize: 11, color: Colors.orangeAccent)),
                const SizedBox(height: 12),
                const Text('ADSTERRA & PROMO SETTINGS', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFF59E0B))),
                const SizedBox(height: 8),
                TextField(controller: _joinAdUrlController, decoration: const InputDecoration(labelText: 'Join Ad Direct Link (10 sec)')),
                const SizedBox(height: 8),
                TextField(controller: _roomAdUrlController, decoration: const InputDecoration(labelText: 'Legacy Room Ad URL (unused)')),
                const SizedBox(height: 8),
                TextField(controller: _promoImageUrlController, decoration: const InputDecoration(labelText: 'Promo Image URL')),
                const SizedBox(height: 8),
                TextField(controller: _promoClickUrlController, decoration: const InputDecoration(labelText: 'Promo Click URL')),
                const SizedBox(height: 8),
                TextField(
                  controller: _adsterraBannerCodeController,
                  minLines: 4,
                  maxLines: 8,
                  keyboardType: TextInputType.multiline,
                  decoration: const InputDecoration(
                    labelText: 'Adsterra Banner Code / Key (320×50)',
                    hintText: 'Paste the complete Adsterra HTML / JavaScript banner code',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto Banner Ad ON / OFF'),
                  subtitle: const Text('Personal promo ON hone par automatic banner hide rahega.'),
                  value: _autoBannerAdEnabled,
                  onChanged: (v) => setState(() => _autoBannerAdEnabled = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Top Promo Banner ON / OFF'),
                  value: _promoEnabled,
                  onChanged: (v) => setState(() => _promoEnabled = v),
                ),
                ElevatedButton(
                  onPressed: _saveAdAndPromoConfig,
                  child: const Text('Save Ad & Promo Settings'),
                ),
                const Text('Join button ad link yahin se control hota hai. Custom promo top par aur Adsterra banner bottom par dikhega.', style: TextStyle(fontSize: 11, color: Colors.grey)),
              ]),
            ),
          ),
          if (isSuperAdmin) ...[
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('ABOUT LINKS & RULES EDITOR', style: TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold)), const SizedBox(height: 6), const Text('Har line: Button Name | https://link', style: TextStyle(fontSize: 11, color: Colors.grey)), TextField(controller: _aboutLinksC, minLines: 4, maxLines: 8, decoration: const InputDecoration(labelText: 'Social / Support Links', border: OutlineInputBorder())), const SizedBox(height: 8), TextField(controller: _rulesC, minLines: 4, maxLines: 8, decoration: const InputDecoration(labelText: 'Rules (BGMI Level 30+ etc.)', border: OutlineInputBorder())), ElevatedButton(onPressed: _saveAboutRules, child: const Text('Save About & Rules'))]))),
          ],
          const SizedBox(height: 12),
          const SizedBox(height: 12),
          if (isSuperAdmin) ...[
          TextButton.icon(
            onPressed: _showHistory,
            icon: const Icon(Icons.history, size: 18, color: Color(0xFFF59E0B)),
            label: const Text('All Players History', style: TextStyle(color: Color(0xFFF59E0B))),
          ),
          ],

    ]),
]; 
    // Player app navigation: Matches, Earn, Wallet, Profile.
    // Admin and chat destinations are intentionally not exposed in this player build.
    final navPages = [pages[0], _earnPage(), pages[1], pages[2]];
    return Scaffold(
      appBar: PreferredSize(preferredSize: const Size.fromHeight(76), child: Container(
        decoration: const BoxDecoration(color: Color(0xFF0D141F), border: Border(bottom: BorderSide(color: Color(0xFF1D2F45)))),
        child: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(14, 8, 10, 8), child: Row(children: [
          Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: const [
            Text('SK ESPORTS', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: .8)),
            SizedBox(height: 3), Row(children: [Icon(Icons.verified, color: Color(0xFF10B981), size: 12), SizedBox(width: 4), Text('BGMI  •  LVL 30+ VERIFIED', style: TextStyle(color: Color(0xFF10B981), fontSize: 9, fontWeight: FontWeight.bold, letterSpacing: .5))]),
          ])),
          InkWell(onTap: _showCoinConversion, child: _headerPill(Icons.monetization_on, '$_coins', const Color(0xFFF59E0B))), const SizedBox(width: 6),
          _headerPill(Icons.account_balance_wallet, '₹$_wallet', const Color(0xFF10B981)),
          IconButton(icon: const Icon(Icons.notifications_none, color: Color(0xFF94A3B8)), onPressed: _sync, tooltip: 'Refresh'),
        ]))),
      )),
      body: _loading ? const Center(child: CircularProgressIndicator()) : navPages[_tab],
      floatingActionButton: !_loading && _tab == 1 && _earnTab == 3
          ? FloatingActionButton.extended(onPressed: _shareInvite, backgroundColor: const Color(0xFF10B981), foregroundColor: const Color(0xFF06251D), icon: const Icon(Icons.ios_share_rounded), label: const Text('Invite Friends', style: TextStyle(fontWeight: FontWeight.w900)))
          : null,
      bottomNavigationBar: Column(mainAxisSize:MainAxisSize.min,children:[
        if(_unityReady && _unityBannerEnabled && _unityBannerPlacement.isNotEmpty) SafeArea(top:false,child:SizedBox(height:60,child:_UnityBannerSlot(placement:_unityBannerPlacement,seconds:_unityBannerRefresh))),
        BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        backgroundColor: const Color(0xFF0D141F),
        elevation: 12,
        currentIndex: _tab,
        selectedItemColor: const Color(0xFF10B981),
        unselectedItemColor: const Color(0xFF64748B),
        selectedLabelStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
        unselectedLabelStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
        onTap: (i) { ScaffoldMessenger.of(context).clearSnackBars(); setState(() => _tab = i); },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.gamepad), label: 'Matches'),
          BottomNavigationBarItem(icon: Icon(Icons.task_alt), label: 'Earn'),
          BottomNavigationBarItem(icon: Icon(Icons.account_balance_wallet), label: 'Wallet'),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
      ]),
    );
  }

}

class _BannerEditor extends StatefulWidget {
 const _BannerEditor({required this.config,required this.onSave});
 final Map<String,dynamic> config;
 final Future<void> Function(Map<String,dynamic>) onSave;
 @override State<_BannerEditor> createState()=>_BannerEditorState();
}
class _BannerEditorState extends State<_BannerEditor>{
 late List<Map<String,dynamic>> slides;
 late bool auto;
 bool editing=false;
 @override void initState(){super.initState();final raw=widget.config['promoSlides'];slides=raw is Map?raw.entries.map((e)=>{'id':e.key.toString(),...Map<String,dynamic>.from(e.value as Map)}).toList():<Map<String,dynamic>>[];auto=widget.config['promoAutoSlideEnabled']!=false;}
 Future<void> edit([int? index]) async {
 final image=TextEditingController(text:index==null?'':slides[index]['imageUrl']?.toString()??'');
 final click=TextEditingController(text:index==null?'':slides[index]['clickUrl']?.toString()??'');
 bool enabled=index==null?true:slides[index]['enabled']==true;
 final result=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(title:const Text('Promo slide'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:image,decoration:const InputDecoration(labelText:'Image URL (HTTPS)')),TextField(controller:click,decoration:const InputDecoration(labelText:'Click URL (HTTPS, optional)')),SwitchListTile(title:const Text('Enabled'),value:enabled,onChanged:(v)=>update(()=>enabled=v))]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:(){bool valid(String v){final u=Uri.tryParse(v);return u!=null&&u.scheme=='https'&&u.host.isNotEmpty;}if(!valid(image.text.trim())||(click.text.trim().isNotEmpty&&!valid(click.text.trim())))return;Navigator.pop(ctx,{'imageUrl':image.text.trim(),'clickUrl':click.text.trim(),'enabled':enabled});},child:const Text('Save'))])));
 if(result!=null&&mounted)setState((){if(index==null){slides.add({'id':DateTime.now().microsecondsSinceEpoch.toString(),...result});}else{slides[index]={...slides[index],...result};}});
 }
 Future<void> save() async {await widget.onSave({'promoSlides':{for(final s in slides)s['id']:{'imageUrl':s['imageUrl'],'clickUrl':s['clickUrl'],'enabled':s['enabled']}},'promoAutoSlideEnabled':auto,'promoEnabled':true});}
 @override Widget build(BuildContext context)=>Column(children:[
 SwitchListTile(dense:true,title:const Text('Auto slide enabled • 3 seconds'),value:auto,onChanged:(v)=>setState(()=>auto=v)),
 TextButton.icon(onPressed:()=>setState(()=>editing=!editing),icon:const Icon(Icons.edit),label:Text(editing?'Close':'Edit slides')),
 if(editing)...[for(var i=0;i<slides.length;i++) ListTile(dense:true,title:Text('Slide ${i+1}'),subtitle:Text('${slides[i]['imageUrl']}'),trailing:Row(mainAxisSize:MainAxisSize.min,children:[IconButton(onPressed:()=>edit(i),icon:const Icon(Icons.edit)),IconButton(onPressed:()=>setState(()=>slides.removeAt(i)),icon:const Icon(Icons.delete))])),TextButton.icon(onPressed:()=>edit(),icon:const Icon(Icons.add),label:const Text('Add slide'))],
 FilledButton(onPressed:save,child:const Text('Save promo carousel'))
 ]);
}

class _PromoCarousel extends StatefulWidget {
 const _PromoCarousel({required this.slides,required this.auto});
 final List<Map<String,dynamic>> slides;
 final bool auto;
 @override State<_PromoCarousel> createState()=>_PromoCarouselState();
}
class _PromoCarouselState extends State<_PromoCarousel>{
 final controller=PageController();
 Timer? timer;
 int index=0;
 void schedule(){timer?.cancel();if(widget.auto&&widget.slides.length>1){timer=Timer.periodic(const Duration(seconds:3),(_){if(mounted&&controller.hasClients){index=(index+1)%widget.slides.length;controller.animateToPage(index,duration:const Duration(milliseconds:300),curve:Curves.easeInOut);}});}}
 @override void initState(){super.initState();schedule();}
 @override void didUpdateWidget(covariant _PromoCarousel old){super.didUpdateWidget(old);if(old.auto!=widget.auto||old.slides.length!=widget.slides.length){index=0;if(controller.hasClients)controller.jumpToPage(0);schedule();}}
 @override void dispose(){timer?.cancel();controller.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Card(margin:const EdgeInsets.only(bottom:12),clipBehavior:Clip.antiAlias,child:SizedBox(height:110,child:PageView.builder(controller:controller,itemCount:widget.slides.length,onPageChanged:(i)=>index=i,itemBuilder:(ctx,i){final slide=widget.slides[i];return InkWell(onTap:()async{final u=Uri.tryParse(slide['clickUrl']?.toString()??'');if(u!=null&&u.scheme=='https'&&u.host.isNotEmpty)await launchUrl(u,mode:LaunchMode.externalApplication);},child:Image.network(slide['imageUrl'].toString(),width:double.infinity,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Center(child:Text('SK ESPORTS PROMO'))));})));
}

class _UnityBannerSlot extends StatefulWidget {
 const _UnityBannerSlot({required this.placement,required this.seconds});
 final String placement; final int seconds;
 @override State<_UnityBannerSlot> createState()=>_UnityBannerSlotState();
}
class _UnityBannerSlotState extends State<_UnityBannerSlot>{
 Timer? timer; int generation=0;
 void schedule(){timer?.cancel();timer=Timer.periodic(Duration(seconds:widget.seconds),(_){if(mounted)setState(()=>generation++);});}
 @override void initState(){super.initState();schedule();}
 @override void didUpdateWidget(covariant _UnityBannerSlot old){super.didUpdateWidget(old);if(old.seconds!=widget.seconds||old.placement!=widget.placement){generation++;schedule();}}
 @override void dispose(){timer?.cancel();super.dispose();}
 @override Widget build(BuildContext context)=>KeyedSubtree(key:ValueKey('${widget.placement}-$generation'),child:UnityBannerAd(placementId:widget.placement));
}
