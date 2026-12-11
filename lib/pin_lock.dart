import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const secureStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(encryptedSharedPreferences: true),
);

class PinLockWrapper extends StatefulWidget {
  final Widget child;
  final Color accent;
  final Color bgTop;
  final Color bgBottom;

  const PinLockWrapper({
    super.key,
    required this.child,
    required this.accent,
    required this.bgTop,
    required this.bgBottom,
  });

  @override
  State<PinLockWrapper> createState() => _PinLockWrapperState();
}

class _PinLockWrapperState extends State<PinLockWrapper> with WidgetsBindingObserver {
  String? _savedPin;
  bool _unlocked = true;
  String _input = '';
  bool _loading = true;
  int _attempts = 0;
  int _lockSeconds = 0;
  Timer? _lockTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPin();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lockTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _savedPin != null && _savedPin!.isNotEmpty) {
      setState(() {
        _unlocked = false;
        _input = '';
      });
    }
  }

  Future<void> _loadPin() async {
    final pin = await secureStorage.read(key: 'appPin');
    setState(() {
      _savedPin = pin;
      _unlocked = (pin == null || pin.isEmpty);
      _loading = false;
    });
  }

  void _startCooldown() {
    setState(() {
      _lockSeconds = 30;
      _input = '';
    });
    _lockTimer?.cancel();
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        _lockSeconds--;
        if (_lockSeconds <= 0) {
          _attempts = 0;
          t.cancel();
        }
      });
    });
  }

  void _onDigit(String d) {
    if (_lockSeconds > 0 || _input.length >= 4) return;
    setState(() => _input += d);
    if (_input.length == 4) {
      if (_input == _savedPin) {
        setState(() {
          _unlocked = true;
          _input = '';
          _attempts = 0;
        });
      } else {
        _attempts++;
        if (_attempts >= 5) {
          _startCooldown();
        } else {
          Future.delayed(const Duration(milliseconds: 200), () {
            if (mounted) setState(() => _input = '');
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(backgroundColor: Colors.black);
    if (_unlocked) return widget.child;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [widget.bgTop, widget.bgBottom],
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(_lockSeconds > 0 ? Icons.timer_outlined : Icons.lock_outline, size: 42, color: widget.accent),
              const SizedBox(height: 14),
              Text(
                _lockSeconds > 0 ? 'Подождите $_lockSeconds сек.' : 'Введите ПИН-код',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(4, (i) => Container(
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _input.length ? widget.accent : Colors.white24,
                  ),
                )),
              ),
              const SizedBox(height: 36),
              for (var row in [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['', '0', '<']])
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: row.map((key) {
                    if (key.isEmpty) return const SizedBox(width: 84, height: 74);
                    return Padding(
                      padding: const EdgeInsets.all(6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(40),
                        onTap: () {
                          if (key == '<') {
                            if (_input.isNotEmpty) setState(() => _input = _input.substring(0, _input.length - 1));
                          } else {
                            _onDigit(key);
                          }
                        },
                        child: Container(
                          width: 72,
                          height: 72,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withOpacity(0.1),
                          ),
                          child: key == '<'
                              ? const Icon(Icons.backspace_outlined, size: 22)
                              : Text(key, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w500)),
                        ),
                      ),
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
