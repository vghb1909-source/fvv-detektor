// Ilovaga PIN qo'yish. PIN ochiq saqlanmaydi — faqat uning hash'i.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audit_log.dart';

class Lock {
  static const _key = 'pin_hash';
  static const _salt = 'fvv-detektor-pin-';

  static Future<bool> isSet() async =>
      (await SharedPreferences.getInstance()).getString(_key) != null;

  static Future<void> setPin(String pin) async =>
      (await SharedPreferences.getInstance()).setString(_key, sha256hex(_salt + pin));

  static Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(_key);

  static Future<bool> check(String pin) async =>
      (await SharedPreferences.getInstance()).getString(_key) == sha256hex(_salt + pin);
}

/// Ilova ochilganda ko'rsatiladigan PIN ekrani. PIN to'g'ri bo'lsa [onOk] chaqiriladi.
class LockGate extends StatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  bool? _needPin; // null = tekshirilmoqda
  bool _unlocked = false;

  @override
  void initState() {
    super.initState();
    Lock.isSet().then((v) => setState(() => _needPin = v));
  }

  @override
  Widget build(BuildContext context) {
    if (_needPin == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_needPin == false || _unlocked) return widget.child;
    return _PinScreen(
      title: 'PIN kiriting',
      onSubmit: (pin) async {
        if (await Lock.check(pin)) {
          setState(() => _unlocked = true);
          return null;
        }
        return "PIN noto'g'ri";
      },
    );
  }
}

class _PinScreen extends StatefulWidget {
  final String title;
  final Future<String?> Function(String pin) onSubmit;
  const _PinScreen({required this.title, required this.onSubmit});
  @override
  State<_PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<_PinScreen> {
  String _pin = '';
  String? _error;
  bool _busy = false;

  Future<void> _press(String d) async {
    if (_busy) return;
    if (d == '<') {
      if (_pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
      return;
    }
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length >= 4) {
      setState(() => _busy = true);
      final err = await widget.onSubmit(_pin);
      if (mounted) setState(() {
        _error = err;
        _pin = '';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock, size: 48),
            const SizedBox(height: 12),
            Text(widget.title, style: const TextStyle(fontSize: 20)),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                  4,
                  (i) => Container(
                        margin: const EdgeInsets.all(6),
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _pin.length ? Colors.red : Colors.transparent,
                          border: Border.all(color: Colors.grey),
                        ),
                      )),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ),
            const SizedBox(height: 16),
            for (final row in ['123', '456', '789', '<0 '])
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final d in row.split(''))
                    d == ' '
                        ? const SizedBox(width: 76, height: 64)
                        : SizedBox(
                            width: 76,
                            height: 64,
                            child: TextButton(
                              onPressed: () => _press(d),
                              child: Text(d == '<' ? '⌫' : d,
                                  style: const TextStyle(fontSize: 24)),
                            ),
                          ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Sozlamalarda yangi PIN o'rnatish oynasi
class SetPinSheet extends StatefulWidget {
  const SetPinSheet({super.key});
  @override
  State<SetPinSheet> createState() => _SetPinSheetState();
}

class _SetPinSheetState extends State<SetPinSheet> {
  String? _first;
  @override
  Widget build(BuildContext context) {
    return _PinScreen(
      title: _first == null ? 'Yangi PIN (4 raqam)' : 'PIN ni takrorlang',
      onSubmit: (pin) async {
        if (_first == null) {
          setState(() => _first = pin);
          return null;
        }
        if (_first != pin) {
          setState(() => _first = null);
          return 'Mos kelmadi, qaytadan';
        }
        await Lock.setPin(pin);
        if (mounted) Navigator.pop(context, true);
        return null;
      },
    );
  }
}
