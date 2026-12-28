import 'package:flutter/material.dart';

import 'curriculum_subject.dart';

class Skill {
  final String id;
  final String name;
  final String description;
  final String instructions;
  final String subjectId;
  final String code;
  final bool isPinned;
  final String icon;

  const Skill({
    required this.id,
    required this.name,
    required this.description,
    required this.instructions,
    this.subjectId = 'arabic',
    this.code = '',
    this.isPinned = false,
    this.icon = 'auto_awesome',
  });

  Skill copyWith({
    String? id,
    String? name,
    String? description,
    String? instructions,
    String? subjectId,
    String? code,
    bool? isPinned,
    String? icon,
  }) {
    return Skill(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      instructions: instructions ?? this.instructions,
      subjectId: subjectId ?? this.subjectId,
      code: code ?? this.code,
      isPinned: isPinned ?? this.isPinned,
      icon: icon ?? this.icon,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'description': description,
        'instructions': instructions,
        'subject_id': subjectId,
        'code': code,
        'is_pinned': isPinned ? 1 : 0,
        'icon': icon,
      };

  factory Skill.fromMap(Map<String, Object?> map) => Skill(
        id: map['id']?.toString() ?? '',
        name: map['name']?.toString() ?? '',
        description: map['description']?.toString() ?? '',
        instructions: map['instructions']?.toString() ?? '',
        subjectId: map['subject_id']?.toString() ?? 'arabic',
        code: map['code']?.toString() ?? '',
        isPinned: (map['is_pinned'] as int? ?? 0) == 1,
        icon: map['icon']?.toString() ?? 'auto_awesome',
      );

  static const Map<String, IconData> iconOptions = {
    'auto_awesome': Icons.auto_awesome_rounded,
    'menu_book': Icons.menu_book_rounded,
    'calculate': Icons.calculate_rounded,
    'science': Icons.science_rounded,
    'translate': Icons.translate_rounded,
    'edit_note': Icons.edit_note_rounded,
    'psychology': Icons.psychology_rounded,
    'code': Icons.code_rounded,
    'quiz': Icons.quiz_rounded,
    'lightbulb': Icons.lightbulb_outline_rounded,
    'school': Icons.school_outlined,
    'history_edu': Icons.history_edu_rounded,
  };

  IconData get iconData => iconOptions[icon] ?? Icons.auto_awesome_rounded;

  CurriculumSubject get subject => CurriculumSubject.byId(subjectId);
}
