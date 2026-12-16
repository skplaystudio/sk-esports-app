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
  static const green = Color(0xFF10B981);
  static const gold = Color(0xFFF59E0B);
  static const bg = Color(0xFF06090E);
  static const surface = Color(0xFF0D141F);
  static const raised = Color(0xFF131E2E);
  static const muted = Color(0xFF94A3B8);

  Future<void> open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) {
      try { await launchUrl(uri, mode: LaunchMode.externalApplication); } catch (_) {}
    }
  }

  void info(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget heading(String title, String subtitle) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 18, 2, 10),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: .5)),
      const SizedBox(height: 3),
      Text(subtitle, style: const TextStyle(color: muted, fontSize: 11)),
    ]),
  );

  Widget panel({required Widget child, EdgeInsets padding = const EdgeInsets.all(14)}) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFF1D2F45))),
    child: child,
  );

  Widget actionTile(IconData icon, String title, String subtitle, String action,
      VoidCallback onTap, {Color color = green}) => panel(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    child: Row(children: [
      Container(width: 42, height: 42, decoration: BoxDecoration(
        color: color.withOpacity(.13), borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: color)),
      const SizedBox(width: 11),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
        const SizedBox(height: 3),
        Text(subtitle, style: const TextStyle(color: muted, fontSize: 10)),
      ])),
      const SizedBox(width: 5),
      OutlinedButton(onPressed: onTap, style: OutlinedButton.styleFrom(
        foregroundColor: color, side: BorderSide(color: color.withOpacity(.5)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: Text(action, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900))),
    ]),
  );

  Widget tasks() => ListView(padding: const EdgeInsets.fromLTRB(14, 2, 14, 20), children: [
    heading('REFER & EARN', 'Invite friends and grow your SK ESPORTS squad'),
    panel(child: Row(children: [
      const Icon(Icons.confirmation_number_outlined, color: gold, size: 28),
      const SizedBox(width: 12),
      const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('YOUR REFERRAL CODE', style: TextStyle(color: muted, fontSize: 9, fontWeight: FontWeight.w800)),
        SizedBox(height: 4),
        Text('SKSAHID', style: TextStyle(color: gold, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
      ])),
      IconButton(onPressed: () async {
        await Clipboard.setData(const ClipboardData(text: 'SKSAHID'));
        if (mounted) info('Referral code copied');
      }, icon: const Icon(Icons.copy, color: green)),
    ])),
    heading('OFFICIAL CHANNEL TASKS', 'Visit our official social channels'),
    actionTile(Icons.send, 'Telegram Community', '@SK_ESPORTSOFFICIAL', 'OPEN',
      () => open('https://t.me/SK_ESPORTSOFFICIAL'), color: const Color(0xFF38BDF8)),
    const SizedBox(height: 8),
    actionTile(Icons.play_circle_fill, 'YouTube Channel', 'SK Sahid YT', 'OPEN',
      () => open('https://youtube.com/@sk_sahidyt'), color: Colors.redAccent),
    const SizedBox(height: 8),
    actionTile(Icons.camera_alt, 'Instagram', 'SK Sahid YT 07', 'OPEN',
      () => open('https://www.instagram.com/sksahidyt07/'), color: Colors.pinkAccent),
    heading('MORE WAYS TO EARN', 'Discover partner offers'),
    actionTile(Icons.local_offer_outlined, 'Tapjoy Offers', 'Explore available app and game offers', 'EXPLORE',
      () => info('Offerwall connection will be added in the rewards integration.'), color: gold),
  ]);

  Widget watch() => ListView(padding: const EdgeInsets.fromLTRB(14, 2, 14, 20), children: [
    heading('DAILY STREAK', 'Keep your streak active every day'),
    panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.local_fire_department, color: gold, size: 30),
        const SizedBox(width: 9),
        const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('7-DAY STREAK', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
          Text('Daily login rewards', style: TextStyle(color: muted, fontSize: 10)),
        ])),
        Text('0 / 7', style: TextStyle(color: gold, fontWeight: FontWeight.w900)),
      ]),
      const SizedBox(height: 15),
      Row(children: List.generate(7, (i) => Expanded(child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(color: raised, borderRadius: BorderRadius.circular(9),
          border: Border.all(color: const Color(0xFF26384B))),
        child: Column(children: [
          Icon(i == 6 ? Icons.card_giftcard : Icons.calendar_today,
            color: i == 6 ? gold : muted, size: 15),
          const SizedBox(height: 5),
          Text('D${i + 1}', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800)),
        ]),
      )))),
    ])),
    heading('WATCH & EARN', 'Earn coins from daily reward activities'),
    panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Container(width: 44, height: 44, decoration: BoxDecoration(
          color: gold.withOpacity(.13), borderRadius: BorderRadius.circular(13)),
          child: const Icon(Icons.ondemand_video, color: gold, size: 25)),
        const SizedBox(width: 11),
        const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('WATCH A REWARDED AD', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
          SizedBox(height: 4),
          Text('+10 coins per ad', style: TextStyle(color: gold, fontWeight: FontWeight.w800, fontSize: 11)),
        ])),
        ElevatedButton(onPressed: () => info('Rewarded-ad provider integration is required before coins can be credited.'),
          style: ElevatedButton.styleFrom(backgroundColor: green, foregroundColor: bg),
          child: const Text('WATCH AD', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900))),
      ]),
      const Divider(height: 22, color: Color(0xFF26384B)),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: const [
        Text('DAILY LIMIT', style: TextStyle(color: muted, fontSize: 9)),
        Text('0 / 20 ADS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
      ]),
      const SizedBox(height: 7),
      ClipRRect(borderRadius: BorderRadius.circular(8), child: const LinearProgressIndicator(
        value: 0, minHeight: 6, backgroundColor: raised, valueColor: AlwaysStoppedAnimation(green))),
      const SizedBox(height: 9),
      const Row(children: [
        Icon(Icons.refresh, size: 13, color: muted),
        SizedBox(width: 5),
        Text('Daily refresh: 5:00 AM', style: TextStyle(color: muted, fontSize: 10)),
        Spacer(),
        Icon(Icons.timer_outlined, size: 13, color: muted),
        SizedBox(width: 4),
        Text('5s cooldown', style: TextStyle(color: muted, fontSize: 10)),
      ]),
    ])),
    const SizedBox(height: 9),
    panel(child: Row(children: [
      Container(width: 44, height: 44, decoration: BoxDecoration(
        color: green.withOpacity(.13), borderRadius: BorderRadius.circular(13)),
        child: const Icon(Icons.card_giftcard, color: green, size: 25)),
      const SizedBox(width: 11),
      const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('DAILY BONUS CRATE', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
        SizedBox(height: 4),
        Text('Bonus coins and daily surprises', style: TextStyle(color: muted, fontSize: 10)),
      ])),
      TextButton(onPressed: () => info('Bonus crate rewards will be enabled with the verified rewards service.'),
        child: const Text('OPEN', style: TextStyle(color: green, fontWeight: FontWeight.w900))),
    ])),
  ]);

  Widget youtube() => ListView(padding: const EdgeInsets.fromLTRB(14, 2, 14, 20), children: [
    heading('YOUTUBE VIDEO TASKS', 'Watch videos from the official SK Sahid YT channel'),
    actionTile(Icons.smart_display, 'SK Sahid YT', 'Open the official video channel', 'VIEW VIDEOS',
      () => open('https://youtube.com/@sk_sahidyt'), color: Colors.redAccent),
    heading('VIDEO CHALLENGES', 'Your video task list'),
    panel(child: Row(children: [
      const Icon(Icons.play_circle_outline, color: Colors.redAccent, size: 30),
      const SizedBox(width: 11),
      const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('LATEST VIDEO TASKS', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
        SizedBox(height: 4),
        Text('Official video challenges will appear here.', style: TextStyle(color: muted, fontSize: 10)),
      ])),
      const Icon(Icons.chevron_right, color: muted),
    ])),
  ]);

  @override
  Widget build(BuildContext context) {
    const labels = ['Tasks', 'Watch & Earn', 'YouTube Video'];
    return Column(children: [
      Container(width: double.infinity, padding: const EdgeInsets.fromLTRB(16, 16, 16, 13),
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF12352B), surface, Color(0xFF12101B)]),
          border: Border(bottom: BorderSide(color: Color(0xFF1D2F45)))),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('EARN CENTER', style: TextStyle(color: green, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 1)),
          SizedBox(height: 4),
          Text('Tasks • Daily rewards • Video challenges', style: TextStyle(color: muted, fontSize: 11)),
        ])),
      Padding(padding: const EdgeInsets.fromLTRB(8, 9, 8, 4), child: Row(children: List.generate(3, (i) => Expanded(child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: ChoiceChip(label: SizedBox(width: double.infinity, child: Text(labels[i],
          textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800))),
          selected: selected == i, onSelected: (_) => setState(() => selected = i),
          selectedColor: green.withOpacity(.22), backgroundColor: surface, showCheckmark: false),
      ))))),
      Expanded(child: IndexedStack(index: selected, children: [tasks(), watch(), youtube()])),
    ]);
  }
}
