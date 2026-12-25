import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../auth/presentation/auth_controller.dart';
import '../application/attendance_providers.dart';
import '../data/supabase_attendance_repository.dart';

class QrAttendanceScannerScreen extends ConsumerStatefulWidget {
  const QrAttendanceScannerScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<QrAttendanceScannerScreen> createState() =>
      _QrAttendanceScannerScreenState();
}

class _QrAttendanceScannerScreenState
    extends ConsumerState<QrAttendanceScannerScreen>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController();
  bool _busy = false;
  String? _lastToken;
  String? _message;
  bool _success = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) {
      _controller.start();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _controller.stop();
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy || !mounted) return;
    final token = capture.barcodes
        .map((barcode) => barcode.rawValue)
        .whereType<String>()
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    if (token.isEmpty || token == _lastToken) return;
    if (!QrAttendanceTokenValidator.isValid(token)) {
      setState(() => _message = 'رمز QR غير صالح.');
      return;
    }

    setState(() {
      _busy = true;
      _lastToken = token;
      _message = 'جارٍ التحقق من الخادم...';
      _success = false;
    });
    await _controller.stop();
    try {
      final actor = ref.read(authControllerProvider).profile;
      final repository = ref.read(attendanceRepositoryProvider);
      if (actor == null || repository is! SupabaseAttendanceRepository) {
        throw const DirectQrFailure(
            'يتطلب تسجيل QR جلسة مستخدم واتصالًا بالخادم.');
      }
      final result = await repository.recordQrAttendance(
        actor: actor,
        token: token,
        sessionId: widget.sessionId,
      );
      if (!mounted) return;
      setState(() {
        _success = true;
        _message = result.created
            ? 'تم تسجيل حضور الطالب بنجاح.'
            : 'الطالب مسجل حضوره مسبقًا.';
      });
    } on DirectQrFailure catch (error) {
      if (mounted) {
        setState(() {
          _message = error.message;
          _lastToken = null;
        });
      }
    } on InvalidQrAttendanceResponseException catch (error) {
      if (mounted) {
        setState(() {
          _message = error.message;
          _lastToken = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _message =
              'تعذر تسجيل الحضور. يتطلب تسجيل QR اتصالًا بالإنترنت وحصة صالحة.';
          _lastToken = null;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _controller.start();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تسجيل الحضور عبر QR')),
        body: Column(
          children: [
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  MobileScanner(
                    controller: _controller,
                    onDetect: _onDetect,
                    errorBuilder: (context, error) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Text(
                          'تعذر تشغيل الكاميرا. تحقق من الصلاحية ثم حاول مرة أخرى.',
                          textAlign: TextAlign.center,
                          style: AppTypography.bodyMedium
                              .copyWith(color: AppColors.error),
                        ),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: Container(
                      width: 260,
                      height: 260,
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.accent, width: 3),
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),
                  if (_busy)
                    const ColoredBox(
                      color: Color(0x66000000),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                children: [
                  const Text(
                    'وجّه الكاميرا نحو رمز QR الخاص بالطالب. يتطلب التسجيل اتصالًا فعليًا بالخادم.',
                    textAlign: TextAlign.center,
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      _message!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _success ? AppColors.success : AppColors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _controller.start(),
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة تشغيل الكاميرا'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DirectQrFailure implements Exception {
  const DirectQrFailure(this.message);
  final String message;
}

abstract final class QrAttendanceTokenValidator {
  static bool isValid(String value) =>
      RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(value);
}
