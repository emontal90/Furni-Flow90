import 'package:flutter/material.dart';
import '../components/app_logo.dart';
import '../components/refreshable_empty_view.dart';
import '../components/searchable_picker.dart';
import '../core/app_events.dart';
import '../core/app_notification.dart';
import '../core/app_theme.dart';
import '../core/db_helper.dart';
import '../core/upholsterer_helper.dart';

class UpholsterersManagementScreen extends StatefulWidget {
  const UpholsterersManagementScreen({super.key});

  @override
  State<UpholsterersManagementScreen> createState() =>
      _UpholsterersManagementScreenState();
}

class _UpholsterersManagementScreenState
    extends State<UpholsterersManagementScreen> {
  bool _isLoading = true;
  List<Map<String, dynamic>> _upholsterers = [];
  Map<String, int> _txCountByName = {};
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _load();
    AppEvents.instance.refreshNotifier.addListener(_load);
  }

  @override
  void dispose() {
    AppEvents.instance.refreshNotifier.removeListener(_load);
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await UpholstererHelper.listUpholsterers();
    final db = await DBHelper.instance.database;
    final Map<String, int> counts = {};
    try {
      final rows = await db.rawQuery(
        'SELECT TRIM(upholsterer_name) AS name, COUNT(*) AS cnt FROM upholsterer_transactions GROUP BY TRIM(upholsterer_name)',
      );
      for (final r in rows) {
        final n = (r['name'] ?? '').toString().trim();
        if (n.isNotEmpty) {
          counts[n] = (r['cnt'] as int?) ?? 0;
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _upholsterers = list;
        _txCountByName = counts;
        _isLoading = false;
      });
    }
  }

  Future<void> _openAddOrEditDialog({Map<String, dynamic>? existing}) async {
    final bool isEdit = existing != null;
    final oldName = isEdit ? (existing['name'] ?? '').toString().trim() : '';
    final nameCtrl = TextEditingController(text: oldName);
    final phoneCtrl = TextEditingController(
      text: isEdit ? (existing['phone'] ?? '').toString().trim() : '',
    );
    bool isSaving = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: AppTheme.modalSheetPadding(ctx, top: 14),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      isEdit ? Icons.edit_rounded : Icons.person_add_alt_1_rounded,
                      color: AppTheme.accentOnSurface(ctx),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isEdit ? 'تعديل بيانات المنجد' : 'إضافة منجد جديد',
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: isSaving ? null : () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  autofocus: !isEdit,
                  decoration: InputDecoration(
                    labelText: 'اسم المنجد / الورشة *',
                    prefixIcon: const Icon(Icons.person_outline_rounded),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: 'رقم الهاتف (اختياري)',
                    prefixIcon: const Icon(Icons.phone_outlined),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryNavy,
                    foregroundColor: AppTheme.brightGold,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final newName = nameCtrl.text.trim();
                          if (newName.isEmpty) {
                            AppNotification.showError(context, 'يرجى إدخال اسم المنجد');
                            return;
                          }
                          setModalState(() => isSaving = true);
                          try {
                            if (isEdit) {
                              await UpholstererHelper.updateUpholsterer(
                                id: existing['id'] as int,
                                oldName: oldName,
                                newName: newName,
                                phone: phoneCtrl.text.trim(),
                              );
                            } else {
                              await UpholstererHelper.addUpholsterer(
                                name: newName,
                                phone: phoneCtrl.text.trim(),
                              );
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              AppNotification.showSuccess(
                                context,
                                isEdit
                                    ? 'تم تحديث بيانات المنجد "$newName" بنجاح'
                                    : 'تمت إضافة المنجد "$newName" بنجاح',
                              );
                            }
                          } catch (e) {
                            if (ctx.mounted) setModalState(() => isSaving = false);
                            if (mounted) {
                              AppNotification.showError(context, e.toString().replaceFirst('Bad state: ', ''));
                            }
                          }
                        },
                  icon: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check_circle_rounded),
                  label: Text(
                    isEdit ? 'حفظ التعديلات' : 'إضافة المنجد',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      nameCtrl.dispose();
      phoneCtrl.dispose();
    });
  }

  Future<void> _openMergeDialog() async {
    if (_upholsterers.length < 2) {
      AppNotification.showInfo(context, 'يجب وجود منجدين اثنين على الأقل لتنفيذ الدمج');
      return;
    }

    final names = _upholsterers
        .map((u) => (u['name'] ?? '').toString().trim())
        .where((n) => n.isNotEmpty)
        .toList();

    String? first = names[0];
    String? second = names[1];
    final targetNameCtrl = TextEditingController(text: first);
    final targetPhoneCtrl = TextEditingController(
      text: (_upholsterers[0]['phone'] ?? '').toString().trim(),
    );
    bool isSaving = false;

    String findPhone(String? name) {
      if (name == null) return '';
      final match = _upholsterers.cast<Map<String, dynamic>?>().firstWhere(
            (u) => (u?['name'] ?? '').toString().trim() == name,
            orElse: () => null,
          );
      return (match?['phone'] ?? '').toString().trim();
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: AppTheme.modalSheetPadding(ctx, top: 14),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.merge_type_rounded, color: AppTheme.accentOnSurface(ctx)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'دمج اسمي منجد في اسم واحد',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: isSaving ? null : () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.warningBg(ctx),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.warningBorder(ctx)),
                  ),
                  child: Text(
                    'سيتم دمج الاسمين وتحويل جميع الأرصدة والفواتير وسجلات التسليم والاستلام وكشف الحساب تحت الاسم الجديد الموحّد.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.warningFg(ctx),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: first,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'الاسم الأول',
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: names
                      .map((n) => DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) {
                    setModalState(() {
                      first = v;
                      if (second == first) {
                        second = names.firstWhere((n) => n != first, orElse: () => '');
                      }
                      if (first != null && first!.isNotEmpty) {
                        targetNameCtrl.text = first!;
                        final p = findPhone(first);
                        if (p.isNotEmpty) targetPhoneCtrl.text = p;
                      }
                    });
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: names.contains(second) ? second : null,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'الاسم الثاني',
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: names
                      .where((n) => n != first)
                      .map((n) => DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => setModalState(() => second = v),
                ),
                const SizedBox(height: 10),
                if (first != null && second != null && second!.isNotEmpty) ...[
                  Wrap(
                    spacing: 6,
                    children: [
                      ActionChip(
                        label: Text('اعتماد: $first', style: const TextStyle(fontSize: 11.5)),
                        onPressed: () => setModalState(() {
                          targetNameCtrl.text = first!;
                          final p = findPhone(first);
                          if (p.isNotEmpty) targetPhoneCtrl.text = p;
                        }),
                      ),
                      ActionChip(
                        label: Text('اعتماد: $second', style: const TextStyle(fontSize: 11.5)),
                        onPressed: () => setModalState(() {
                          targetNameCtrl.text = second!;
                          final p = findPhone(second);
                          if (p.isNotEmpty) targetPhoneCtrl.text = p;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                TextField(
                  controller: targetNameCtrl,
                  decoration: InputDecoration(
                    labelText: 'الاسم الجديد الموحّد *',
                    prefixIcon: const Icon(Icons.badge_outlined),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: targetPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: 'رقم الهاتف (اختياري)',
                    prefixIcon: const Icon(Icons.phone_outlined),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryNavy,
                    foregroundColor: AppTheme.brightGold,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final tName = targetNameCtrl.text.trim();
                          if (first == null || second == null || second!.isEmpty || tName.isEmpty) {
                            AppNotification.showError(context, 'يرجى تحديد الاسمين والاسم الجديد الموحّد');
                            return;
                          }
                          setModalState(() => isSaving = true);
                          try {
                            await UpholstererHelper.mergeUpholsterers(
                              firstName: first!,
                              secondName: second!,
                              targetName: tName,
                              targetPhone: targetPhoneCtrl.text.trim(),
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              AppNotification.showSuccess(
                                context,
                                'تم دمج "$first" و"$second" تحت اسم "$tName" وتحويل جميع الأرصدة بنجاح',
                              );
                            }
                          } catch (e) {
                            if (ctx.mounted) setModalState(() => isSaving = false);
                            if (mounted) AppNotification.showError(context, 'تعذر الدمج: $e');
                          }
                        },
                  icon: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.merge_type_rounded),
                  label: const Text(
                    'تنفيذ الدمج وتحويل الأرصدة',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      targetNameCtrl.dispose();
      targetPhoneCtrl.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final normQ = SearchableSelectFormField.normalizeArabic(_searchQuery);
    final filtered = normQ.isEmpty
        ? _upholsterers
        : _upholsterers.where((u) {
            final name = (u['name'] ?? '').toString();
            final phone = (u['phone'] ?? '').toString();
            return SearchableSelectFormField.normalizeArabic(name).contains(normQ) ||
                phone.contains(_searchQuery.trim());
          }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const AppBarTitleWithLogo(title: 'إدارة أسماء المنجدين'),
        actions: [
          if (_upholsterers.length >= 2)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.royalGold,
                  side: const BorderSide(color: AppTheme.royalGold),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _openMergeDialog,
                icon: const Icon(Icons.merge_type_rounded, size: 17),
                label: const Text('دمج اسمين', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              ),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryNavy,
                foregroundColor: AppTheme.royalGold,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => _openAddOrEditDialog(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('إضافة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                  color: AppTheme.filterBarBg(context),
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'بحث باسم المنجد أو رقم الهاتف...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                setState(() {
                                  _searchCtrl.clear();
                                  _searchQuery = '';
                                });
                              },
                            )
                          : null,
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: filtered.isEmpty
                        ? RefreshableEmptyView(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _searchQuery.trim().isNotEmpty
                                    ? 'لا توجد نتائج مطابقة للبحث "${_searchQuery.trim()}".'
                                    : 'لا يوجد منجدون مسجلون حالياً.\nاضغط على (+) لإضافة منجد جديد.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.grey, fontSize: 15),
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 80),
                            itemCount: filtered.length,
                            itemBuilder: (ctx, i) {
                              final u = filtered[i];
                              final name = (u['name'] ?? '').toString().trim();
                              final phone = (u['phone'] ?? '').toString().trim();
                              final txCount = _txCountByName[name] ?? 0;

                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(color: AppTheme.borderColor(ctx)),
                                ),
                                child: ListTile(
                                  leading: const CircleAvatar(
                                    backgroundColor: AppTheme.primaryNavy,
                                    foregroundColor: AppTheme.royalGold,
                                    child: Icon(Icons.handyman_rounded, size: 20),
                                  ),
                                  title: Text(
                                    name,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                  ),
                                  subtitle: Text(
                                    phone.isNotEmpty
                                        ? 'هاتف: $phone • الحركات: $txCount'
                                        : 'بدون رقم هاتف • الحركات: $txCount',
                                    style: TextStyle(fontSize: 12, color: AppTheme.textMuted(ctx)),
                                  ),
                                  trailing: IconButton(
                                    tooltip: 'تعديل الاسم أو الهاتف',
                                    icon: Icon(Icons.edit_rounded, color: AppTheme.accentOnSurface(ctx)),
                                    onPressed: () => _openAddOrEditDialog(existing: u),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
    );
  }
}
