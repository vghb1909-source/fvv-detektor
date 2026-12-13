// Tekshiruv jurnali + butlik tekshiruvi + PIN sozlamasi.
import 'package:flutter/material.dart';

import '../pro/app_lock.dart';
import '../pro/audit_log.dart';
import '../report/pdf_report.dart';

class JournalScreen extends StatefulWidget {
  const JournalScreen({super.key});
  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  final _log = AuditLog();
  List<AuditEntry> _entries = [];
  int? _broken; // buzilgan dalolatnoma raqami
  bool _pinSet = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final e = await _log.load();
    final b = await _log.verify();
    final p = await Lock.isSet();
    setState(() {
      _entries = e.reversed.toList();
      _broken = b;
      _pinSet = p;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final ok = _broken == null;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        // ---- Butlik holati ----
        Card(
          color: (ok ? Colors.green : Colors.red).withOpacity(0.15),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(ok ? Icons.verified : Icons.gpp_bad, color: ok ? Colors.green : Colors.red),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    ok
                        ? 'Jurnal butun: ${_entries.length} ta dalolatnoma, hech biri o\'zgartirilmagan.'
                        : 'DIQQAT: jurnal buzilgan (#$_broken dalolatnomadan boshlab). '
                            "Ma'lumot o'zgartirilgan yoki o'chirilgan bo'lishi mumkin.",
                    style: TextStyle(color: ok ? Colors.green : Colors.red),
                  ),
                ),
              ],
            ),
          ),
        ),

        // ---- PIN ----
        Card(
          child: SwitchListTile(
            secondary: const Icon(Icons.lock),
            title: const Text('Ilovaga PIN qo\'yish'),
            subtitle: const Text('Ochilganda 4 raqamli kod so\'raladi'),
            value: _pinSet,
            onChanged: (v) async {
              if (v) {
                final set = await showModalBottomSheet<bool>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const SizedBox(height: 560, child: SetPinSheet()),
                );
                if (set == true && mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('PIN o\'rnatildi')));
                }
              } else {
                await Lock.clear();
              }
              _refresh();
            },
          ),
        ),

        const SizedBox(height: 12),
        const Text('Dalolatnomalar jurnali', style: TextStyle(fontWeight: FontWeight.bold)),
        const Text('Har bir chiqarilgan PDF shu yerga yoziladi. Yozuvlar bir-biriga nazorat '
            'kodi bilan bog\'langan, shuning uchun keyin o\'zgartirib bo\'lmaydi.'),
        const SizedBox(height: 8),
        if (_entries.isEmpty)
          const Text('Hali dalolatnoma chiqarilmagan.')
        else
          for (final e in _entries)
            Card(
              child: ListTile(
                leading: CircleAvatar(child: Text('${e.seq}')),
                title: Text(e.place.isEmpty ? '(joy ko\'rsatilmagan)' : e.place),
                subtitle: Text('${fmtDate(DateTime.parse(e.at))}\n'
                    '${e.inspector.isEmpty ? '' : '${e.inspector} • '}${e.summary}\n'
                    'Nazorat kodi: ${e.shortCode}'),
                isThreeLine: true,
              ),
            ),
      ],
    );
  }
}
