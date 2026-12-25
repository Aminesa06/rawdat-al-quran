import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../data/supabase_groups_repository.dart';
import '../domain/group_instructor.dart';
import 'groups_providers.dart';

/// شاشة إسناد مؤطر موجود مسبقاً إلى فوج وفق إطار Figma 23:3132.
class AssignInstructorScreen extends ConsumerStatefulWidget {
  const AssignInstructorScreen({
    required this.groupId,
    super.key,
  });

  final String groupId;

  @override
  ConsumerState<AssignInstructorScreen> createState() => _AssignInstructorScreenState();
}

class _AssignInstructorScreenState extends ConsumerState<AssignInstructorScreen> {
  final _searchController = TextEditingController();
  InstructorRoleType _roleType = InstructorRoleType.primary;
  List<AssignableInstructor> _results = const [];
  bool _isLoading = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final list = await ref.read(groupsRepositoryProvider).searchAssignableInstructors(
            groupId: widget.groupId,
            query: _searchController.text.trim(),
          );
      if (!mounted) return;
      setState(() {
        _results = list;
        _isLoading = false;
      });
    } on OfflineOperationException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'تعذر تحميل قائمة المؤطرين.';
        _isLoading = false;
      });
    }
  }

  Future<void> _assign(AssignableInstructor instructor) async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await ref.read(groupsRepositoryProvider).assignInstructor(
            groupId: widget.groupId,
            instructorId: instructor.id,
            roleType: _roleType,
          );
      ref.invalidate(groupInstructorsProvider(widget.groupId));
      ref.invalidate(assignedGroupsProvider);
      if (!mounted) return;
      context.pop();
    } on OfflineOperationException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } on PostgrestException catch (e) {
      if (!mounted) return;
      if (e.code == '23505') {
        setState(() => _errorMessage = 'هذا المؤطّر مسند بالفعل إلى هذا الفوج.');
      } else {
        setState(() => _errorMessage = 'تعذر إسناد المؤطّر.');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = 'حدث خطأ أثناء إسناد المؤطّر.');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إسناد مؤطّر موجود')),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('نوع الإسناد', style: AppTypography.label),
            const SizedBox(height: AppSpacing.xs),
            SegmentedButton<InstructorRoleType>(
              segments: const [
                ButtonSegment(
                  value: InstructorRoleType.primary,
                  label: Text('مؤطّر أساسي'),
                ),
                ButtonSegment(
                  value: InstructorRoleType.assistant,
                  label: Text('مؤطّر مساعد'),
                ),
              ],
              selected: {_roleType},
              onSelectionChanged: _isSubmitting
                  ? null
                  : (s) => setState(() => _roleType = s.first),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: 'ابحث بالاسم أو اسم المستخدم',
                suffixIcon: IconButton(
                  icon: const Icon(Icons.search),
                  onPressed: _isLoading ? null : _search,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: AppSpacing.md),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
                  border: Border.all(color: AppColors.error),
                ),
                child: Text(
                  _errorMessage!,
                  style: AppTypography.body.copyWith(color: AppColors.error),
                ),
              ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty
                      ? Center(
                          child: Text(
                            'لا يوجد مؤطّرون متاحون للإسناد.',
                            style: AppTypography.secondary,
                          ),
                        )
                      : ListView.separated(
                          itemCount: _results.length,
                          separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
                          itemBuilder: (context, index) {
                            final item = _results[index];
                            return Card(
                              child: ListTile(
                                leading: const Icon(Icons.person_add_alt_1, color: AppColors.primary),
                                title: Text(item.fullName, style: AppTypography.bodyMedium),
                                subtitle: Text(item.username, style: AppTypography.secondary),
                                trailing: ElevatedButton(
  style: ElevatedButton.styleFrom(minimumSize: const Size(80, 40)),
  onPressed: _isSubmitting ? null : () => _assign(item),
  child: const Text('إسناد'),
),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
