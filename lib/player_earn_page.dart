import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

class PlayerEarnPage extends StatefulWidget {
  const PlayerEarnPage({super.key});
  @override
  State<PlayerEarnPage> createState() => _PlayerEarnPageState();
}

class _PlayerEarnPageState extends State<PlayerEarnPage> {
  int selected = 0;
  static const green = Color(0xFF10B981), gold = Color(0xFFF59E0B);
  static const surface = Color(0xFF0D141F), muted = Color(0xFF94A3B8);
  Future<void> open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) { try { await launchUrl(uri, mode: LaunchMode.externalApplication); } catch (_) {} }
  }
  Widget section(String title, String sub) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 17, 2, 8),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
      const SizedBox(height: 3), Text(sub, style: const TextStyle(color: muted, fontSize: 11)),
    ]),
  );
  Widget task(IconData icon, String title, String sub, String action, VoidCallback? tap, {Color color = green}) => Card(
    color: surface, margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: CircleAvatar(backgroundColor: color.withOpacity(.14), child: Icon(icon, color: color)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
      subtitle: Text(sub, style: const TextStyle(color: muted, fontSize: 11)),
      trailing: OutlinedButton(onPressed: tap, child: Text(action, style: const TextStyle(fontSize: 10))),
    ),
  );
  Widget notice(String title, String text) => Card(
    color: const Color(0xFF201B10),
    child: ListTile(leading: const Icon(Icons.info_outline, color: gold),
      title: Text(title, style: const TextStyle(color: gold, fontWeight: FontWeight.bold, fontSize: 12)),
      subtitle: Text(text, style: const TextStyle(color: muted, fontSize: 11))),
  );
  Widget tasks() => ListView(padding: const EdgeInsets.all(14), children: [
    section('REFER & EARN', 'Invite your squad to SK ESPORTS'),
    Card(color: surface, child: ListTile(
      title: const Text('YOUR REFERRAL CODE', style: TextStyle(color: muted, fontSize: 10)),
      subtitle: const Text('SKSAHID', style: TextStyle(color: gold, fontSize: 22, fontWeight: FontWeight.w900)),
      trailing: IconButton(icon: const Icon(Icons.copy, color: green), onPressed: () async {
        await Clipboard.setData(const ClipboardData(text: 'SKSAHID'));
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Referral code copied!')));
      }),
    )),
    section('OFFICIAL CHANNEL TASKS', 'Visit our official community channels'),
    task(Icons.telegram, 'Official Telegram', '@SK_ESPORTSOFFICIAL', 'OPEN', () => open('https://t.me/SK_ESPORTSOFFICIAL')),
    task(Icons.play_circle_fill, 'YouTube Channel', 'SK Sahid YT', 'OPEN', () => open('https://youtube.com/@sk_sahidyt'), color: Colors.redAccent),
    task(Icons.camera_alt, 'Instagram', 'SK Sahid YT 07', 'OPEN', () => open('https://www.instagram.com/sksahidyt07/'), color: Colors.pinkAccent),
    section('MORE OFFERS', 'Additional earning partners'),
    task(Icons.local_offer, 'Tapjoy Offerwall', 'Partner connection is not configured', 'UNAVAILABLE', null, color: gold),
    notice('Rewards are protected', 'This build has no verified rewards service for social follows, referrals or offerwall completions. Opening a channel does not add coins or money to your wallet.'),
  ]);
  Widget watch() => ListView(padding: const EdgeInsets.all(14), children: [
    section('WATCH & EARN', 'Daily reward programme'),
    Card(color: surface, child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
      const Icon(Icons.local_fire_department, color: gold, size: 38),
      const SizedBox(height: 8), const Text('7 DAY LOGIN STREAK', style: TextStyle(fontWeight: FontWeight.w900)),
      const SizedBox(height: 5), const Text('Streak rewards are not connected to the live account yet.', textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 11)),
      const SizedBox(height: 14),
      Row(children: List.generate(7, (i) => Expanded(child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2), padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(color: const Color(0xFF06090E), borderRadius: BorderRadius.circular(8)),
        child: const Icon(Icons.lock_outline, size: 14, color: muted),
      )))),
    ]))),
    task(Icons.ondemand_video, 'Watch Reward Ad', '+10 coins per verified ad • Daily limit 20', 'COMING SOON', null, color: gold),
    task(Icons.card_giftcard, 'Daily Bonus Crate', 'Unlock after reward service setup', 'LOCKED', null, color: gold),
    notice('No simulated ad rewards', 'The 5-second cooldown and 5:00 AM reset require a real rewarded-ad callback and server-side verification.'),
  ]);
  Widget youtube() => ListView(padding: const EdgeInsets.all(14), children: [
    section('YOUTUBE VIDEO TASKS', 'Watch official videos and complete verified tasks'),
    task(Icons.ondemand_video, 'SK Sahid YT', 'Open the official channel to view videos', 'OPEN', () => open('https://youtube.com/@sk_sahidyt'), color: Colors.redAccent),
    notice('Video rewards are not active', 'The current Firebase app has no video-completion verification endpoint. Watching a video alone will not credit coins.'),
  ]);
  @override
  Widget build(BuildContext context) {
    const labels = ['Tasks', 'Watch & Earn', 'YouTube Video'];
    return Column(children: [
      Container(width: double.infinity, padding: const EdgeInsets.all(16),
        decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF10251F), surface, Color(0xFF12101B)]),
          border: Border(bottom: BorderSide(color: Color(0xFF1D2F45)))),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('EARN CENTER', style: TextStyle(color: green, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 1)),
          SizedBox(height: 4), Text('Complete tasks and explore rewards', style: TextStyle(color: muted, fontSize: 11)),
        ])),
      Padding(padding: const EdgeInsets.all(8), child: Row(children: List.generate(3, (i) => Expanded(child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: ChoiceChip(label: SizedBox(width: double.infinity, child: Text(labels[i], textAlign: TextAlign.center, style: const TextStyle(fontSize: 10))),
          selected: selected == i, onSelected: (_) => setState(() => selected = i),
          selectedColor: green.withOpacity(.2), backgroundColor: surface, showCheckmark: false),
      ))))),
      Expanded(child: IndexedStack(index: selected, children: [tasks(), watch(), youtube()])),
    ]);
  }
}
