import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/curriculum_subject.dart';
import '../models/skill.dart';
import '../storage/app_storage.dart';

class SkillsPage extends StatefulWidget {
  final ValueChanged<Skill>? onLaunchSkill;

  const SkillsPage({super.key, this.onLaunchSkill});

  @override
  State<SkillsPage> createState() => _SkillsPageState();
}

class _SkillsPageState extends State<SkillsPage> {
  List<Skill> _skills = [];
  bool _isLoading = true;
  bool _isSearching = false;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      setState(() => _query = _searchCtrl.text.trim().toLowerCase());
    });
    _loadSkills();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSkills() async {
    final skills = await AppStorage.loadSkills();
    if (!mounted) return;
    setState(() {
      _skills = skills;
      _isLoading = false;
    });
  }

  List<Skill> _filter(List<Skill> list) {
    if (_query.isEmpty) return list;
    return list
        .where(
          (skill) =>
              skill.name.toLowerCase().contains(_query) ||
              skill.description.toLowerCase().contains(_query) ||
              skill.instructions.toLowerCase().contains(_query),
        )
        .toList();
  }

  Future<void> _openEditor({Skill? existing}) async {
    final saved = await Navigator.push<Skill>(
      context,
      MaterialPageRoute(
        builder: (_) => SkillEditorPage(existingSkill: existing),
      ),
    );
    if (saved != null) {
      await _loadSkills();
    }
  }

  Future<void> _togglePin(Skill skill) async {
    HapticFeedback.selectionClick();
    await AppStorage.toggleSkillPin(skill.id, !skill.isPinned);
    await _loadSkills();
  }

  Future<void> _deleteSkill(Skill skill) async {
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف المهارة؟'),
          content: Text('سيتم حذف مهارة "${skill.name}" نهائيًا.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await AppStorage.deleteSkill(skill.id);
      await _loadSkills();
    }
  }

  void _launchSkill(Skill skill) {
    HapticFeedback.selectionClick();
    if (widget.onLaunchSkill != null) {
      widget.onLaunchSkill!(skill);
    } else {
      Navigator.pop(context, skill);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pinned = _filter(_skills.where((s) => s.isPinned).toList());
    final all = _filter(_skills);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'رجوع',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () {
              if (_isSearching) {
                setState(() {
                  _isSearching = false;
                  _searchCtrl.clear();
                });
              } else {
                Navigator.pop(context);
              }
            },
          ),
          title: _isSearching
              ? TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'ابحث في المهارات...',
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                  ),
                )
              : null,
          actions: [
            IconButton(
              tooltip: _isSearching ? 'إغلاق البحث' : 'بحث',
              icon: Icon(
                _isSearching ? Icons.close_rounded : Icons.search_rounded,
              ),
              onPressed: () {
                setState(() {
                  if (_isSearching) {
                    _isSearching = false;
                    _searchCtrl.clear();
                  } else {
                    _isSearching = true;
                  }
                });
              },
            ),
            IconButton(
              tooltip: 'إنشاء مهارة جديدة',
              icon: const Icon(Icons.add_rounded, size: 26),
              onPressed: () => _openEditor(),
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  Text(
                    'المهارات',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'يمكنك إخبار ذاكرلي بطريقتك المفضلة لتنفيذ المهام',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          height: 1.5,
                        ),
                  ),
                  const SizedBox(height: 24),
                  if (_skills.isEmpty) ...[
                    _EmptySkillsState(
                      isDark: isDark,
                      onCreate: () => _openEditor(),
                    ),
                  ] else if (all.isEmpty && _query.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: Text(
                          'لا توجد مهارات مطابقة لـ "$_query"',
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                  ] else ...[
                    if (pinned.isNotEmpty) ...[
                      _sectionTitle(context, 'المهارات المثبّتة'),
                      const SizedBox(height: 10),
                      ...pinned.map(
                        (skill) => _SkillRow(
                          skill: skill,
                          isDark: isDark,
                          onTap: () => _launchSkill(skill),
                          onTogglePin: () => _togglePin(skill),
                          onEdit: () => _openEditor(existing: skill),
                          onDelete: () => _deleteSkill(skill),
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                    _sectionTitle(context, 'كل المهارات'),
                    const SizedBox(height: 10),
                    ...all.map(
                      (skill) => _SkillRow(
                        skill: skill,
                        isDark: isDark,
                        onTap: () => _launchSkill(skill),
                        onTogglePin: () => _togglePin(skill),
                        onEdit: () => _openEditor(existing: skill),
                        onDelete: () => _deleteSkill(skill),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) => Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
      );
}

class _SkillRow extends StatelessWidget {
  final Skill skill;
  final bool isDark;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _SkillRow({
    required this.skill,
    required this.isDark,
    required this.onTap,
    required this.onTogglePin,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tileColor = isDark ? const Color(0xFF151F32) : Colors.white;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: tileColor,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 6, 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colorScheme.primaryContainer.withValues(
                      alpha: isDark ? 0.55 : 0.85,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      skill.subject.emoji,
                      style: const TextStyle(fontSize: 21),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              skill.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ),
                          if (skill.isPinned) ...[
                            const SizedBox(width: 6),
                            Icon(
                              Icons.push_pin_rounded,
                              size: 14,
                              color: colorScheme.primary,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${skill.subject.label} · @${skill.code} · '
                        '${skill.description.isNotEmpty ? skill.description : skill.instructions}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'خيارات المهارة',
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  onSelected: (value) {
                    if (value == 'pin') onTogglePin();
                    if (value == 'edit') onEdit();
                    if (value == 'delete') onDelete();
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'pin',
                      child: Row(
                        children: [
                          Icon(
                            skill.isPinned
                                ? Icons.push_pin_outlined
                                : Icons.push_pin_rounded,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Text(skill.isPinned ? 'إلغاء التثبيت' : 'تثبيت'),
                        ],
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          Icon(Icons.edit_outlined, size: 18),
                          SizedBox(width: 10),
                          Text('تعديل'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: colorScheme.error,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'حذف',
                            style: TextStyle(color: colorScheme.error),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptySkillsState extends StatelessWidget {
  final bool isDark;
  final VoidCallback onCreate;

  const _EmptySkillsState({required this.isDark, required this.onCreate});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF151F32) : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colorScheme.primary.withValues(alpha: 0.12),
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              size: 30,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'لا توجد مهارات مخصصة بعد',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'أنشئ مهارتك الأولى لتحديد أسلوب ذاكرلي في الشرح، التلخيص، أو حل الأسئلة.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colorScheme.onSurfaceVariant, height: 1.55),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onCreate,
            icon: const Icon(Icons.add_rounded),
            label: const Text('إنشاء مهارة جديدة'),
          ),
        ],
      ),
    );
  }
}

class SkillEditorPage extends StatefulWidget {
  final Skill? existingSkill;

  const SkillEditorPage({super.key, this.existingSkill});

  @override
  State<SkillEditorPage> createState() => _SkillEditorPageState();
}

class _SkillEditorPageState extends State<SkillEditorPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _codeCtrl;
  late final TextEditingController _descriptionCtrl;
  late final TextEditingController _instructionsCtrl;
  late String _selectedSubjectId;
  bool _isSaving = false;
  bool _savedFeedback = false;

  @override
  void initState() {
    super.initState();
    final skill = widget.existingSkill;
    _nameCtrl = TextEditingController(text: skill?.name ?? '');
    _codeCtrl = TextEditingController(text: skill?.code ?? '');
    _descriptionCtrl = TextEditingController(text: skill?.description ?? '');
    _instructionsCtrl = TextEditingController(text: skill?.instructions ?? '');
    _selectedSubjectId = CurriculumSubject.byId(skill?.subjectId).id;
    _nameCtrl.addListener(_onInputChanged);
    _codeCtrl.addListener(_onInputChanged);
    _descriptionCtrl.addListener(_onInputChanged);
    _instructionsCtrl.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (_savedFeedback) {
      setState(() => _savedFeedback = false);
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _descriptionCtrl.dispose();
    _instructionsCtrl.dispose();
    super.dispose();
  }

  bool get _canSave =>
      _nameCtrl.text.trim().isNotEmpty &&
      RegExp(
        r'^[a-z][a-z0-9_]{0,11}$',
        caseSensitive: false,
      ).hasMatch(_codeCtrl.text.trim()) &&
      _instructionsCtrl.text.trim().isNotEmpty;

  Future<void> _save() async {
    if (!_canSave || _isSaving) return;
    setState(() => _isSaving = true);
    HapticFeedback.lightImpact();

    final code = _codeCtrl.text.trim().toLowerCase();
    try {
      final skills = await AppStorage.loadSkills();
      if (skills.any(
        (skill) =>
            skill.id != widget.existingSkill?.id &&
            skill.code.toLowerCase() == code,
      )) {
        if (!mounted) return;
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('هذا الاختصار مستخدم بالفعل؛ اختر اختصاراً آخر.'),
          ),
        );
        return;
      }
    final skill = Skill(
        id:
            widget.existingSkill?.id ??
            DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameCtrl.text.trim(),
      description: _descriptionCtrl.text.trim(),
      instructions: _instructionsCtrl.text.trim(),
        subjectId: _selectedSubjectId,
        code: code,
      isPinned: widget.existingSkill?.isPinned ?? false,
        icon: widget.existingSkill?.icon ?? 'auto_awesome',
    );
    await AppStorage.saveSkill(skill);
    if (!mounted) return;
    setState(() {
      _isSaving = false;
      _savedFeedback = true;
    });
    await Future.delayed(const Duration(milliseconds: 450));
    if (mounted) Navigator.pop(context, skill);
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('تعذر حفظ المهارة: $error')));
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fieldFill = isDark
        ? const Color(0xFF172033)
        : const Color(0xFFF1F5F9);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'رجوع',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.pop(context),
          ),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: FilledButton(
                onPressed: _canSave && !_isSaving ? _save : null,
                style: FilledButton.styleFrom(
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 36),
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(_savedFeedback ? 'تم الحفظ' : 'حفظ'),
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text(
              widget.existingSkill == null ? 'مهارة جديدة' : 'تعديل المهارة',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            _EditorFieldLabel('المادة الدراسية'),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _selectedSubjectId,
              decoration: InputDecoration(
                filled: true,
                fillColor: fieldFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
              items: [
                for (final subject in CurriculumSubject.all)
                  DropdownMenuItem(
                    value: subject.id,
                    child: Text(subject.displayName),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                      setState(() {
                  _selectedSubjectId = value;
                        _savedFeedback = false;
                      });
                    },
                      ),
            const SizedBox(height: 18),
            _EditorFieldLabel('الاختصار بعد @'),
            const SizedBox(height: 8),
            TextField(
              controller: _codeCtrl,
              maxLength: 12,
              textCapitalization: TextCapitalization.none,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_]')),
              ],
              decoration: InputDecoration(
                hintText: 'مثال: a',
                prefixText: '@',
                counterText: '',
                filled: true,
                fillColor: fieldFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                    ),
              ),
            ),
            const SizedBox(height: 18),
            _EditorFieldLabel('الاسم'),
            const SizedBox(height: 8),
            TextField(
              controller: _nameCtrl,
              maxLines: 1,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                hintText: 'مثال: مدرس رياضيات خبير',
                filled: true,
                fillColor: fieldFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(
                    color: colorScheme.primary,
                    width: 1.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            _EditorFieldLabel('الوصف'),
            const SizedBox(height: 8),
            TextField(
              controller: _descriptionCtrl,
              minLines: 2,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: 'صف باختصار وظيفة هذه المهارة...',
                filled: true,
                fillColor: fieldFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(
                    color: colorScheme.primary,
                    width: 1.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            _EditorFieldLabel('التعليمات'),
            const SizedBox(height: 8),
            TextField(
              controller: _instructionsCtrl,
              minLines: 8,
              maxLines: 16,
              decoration: InputDecoration(
                hintText: 'اكتب التعليمات التفصيلية التي يجب أن يلتزم بها ذاكرلي عند استخدام هذه المهارة...',
                alignLabelWithHint: true,
                filled: true,
                fillColor: fieldFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(
                    color: colorScheme.primary,
                    width: 1.5,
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

class _EditorFieldLabel extends StatelessWidget {
  final String text;
  const _EditorFieldLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onSurface,
          ),
    );
  }
}
