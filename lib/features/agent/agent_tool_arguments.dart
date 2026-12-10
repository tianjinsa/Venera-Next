part of 'agent_tools.dart';

extension _AgentToolArguments on AgentTools {
  static const _rowValidated = {
    'comic_read_cover': 'covers',
    'read_web': 'pages',
    'fav_rename_folder': 'renames',
    'source_code_read': 'reads',
    'search_all': 'continuations',
  };

  static Iterable<Map> _parameters(String name) sync* {
    for (final schema in [..._agentToolSchemas, ..._legacySchemas]) {
      final function = schema['function'] as Map;
      if (function['name'] == name) yield function['parameters'] as Map;
    }
  }

  static AgentJson _checkedArguments(String name, AgentJson args) {
    // Older names and shapes remain valid for saved conversations.
    if (name.startsWith('net_fav_') &&
        args.containsKey('folder') &&
        !args.containsKey('folder_id')) {
      args = {...args, 'folder_id': args['folder']}..remove('folder');
    }
    if (name == 'open_page' && args['page'] == 'read_later') {
      args = {...args, 'page': 'later'};
    }
    Map? best;
    var fewest = args.length + 100;
    for (final spec in _parameters(name)) {
      final properties = spec['properties'] as Map;
      final errors =
          args.keys.where((key) => !properties.containsKey(key)).length +
          (spec['required'] as List)
              .where((key) => !args.containsKey(key))
              .length;
      if (errors < fewest) {
        best = spec;
        fewest = errors;
      }
      if (errors == 0) break;
    }
    if (best == null) {
      throw const AgentException('UNKNOWN_TOOL', '工具不在应用允许的清单中');
    }
    _checkValue(args, best, '', name: name, rowValidated: _rowValidated[name]);

    if (args.containsKey('comics') && name != 'download_start') {
      AgentTools._refs(args, maximum: name == 'showcase_comics' ? 30 : 50);
    }
    if (name == 'local_delete') {
      for (final (index, item) in (args['comics'] as List).indexed) {
        _AgentLibraryTools._chapterArgs(
          item,
          field: 'comics[${index + 1}].chapters',
        );
      }
    }
    if (name == 'download_start') _AgentLibraryTools._downloadRequests(args);
    if (name == 'fav_rename_folder' &&
        (args['renames'] as List).any((item) => item is! Map)) {
      final index = (args['renames'] as List).indexWhere(
        (item) => item is! Map,
      );
      throw AgentArgumentException(
        'renames[${index + 1}]',
        'type_mismatch',
        '请提供包含 folder 和 new_name 的对象',
      );
    }
    final keys = switch (name) {
      'fav_create_folder' when args.containsKey('names') => ('names', 50),
      'fav_delete_folder' => ('names', 20),
      'source_install' => ('keys', 20),
      'source_update' when args.containsKey('source_keys') => (
        'source_keys',
        100,
      ),
      'net_fav_add' || 'net_fav_remove' => ('comic_ids', 20),
      _ => null,
    };
    if (keys != null) _AgentCatalogTools._keys(args, keys.$1, keys.$2);
    final folders = switch (name) {
      'fav_add' => ['folder'],
      'fav_remove' ||
      'updates_set_folder' when args.containsKey('folder') => ['folder'],
      'fav_move' => ['from_folder', 'to_folder'],
      'fav_create_folder' when args.containsKey('name') => ['name'],
      _ => const <String>[],
    };
    for (final field in folders) {
      final value = AgentTools._text(args, field);
      AgentTools._validateFolderName(
        field == 'name' ? value.trim() : value,
        field,
      );
    }
    final alternatives = switch (name) {
      'source_library_update' || 'blocked_words_update' => ['add', 'remove'],
      'source_backup_update' => ['create', 'restore', 'delete'],
      _ => const <String>[],
    };
    if (alternatives.isNotEmpty &&
        !alternatives.any(
          (key) => args[key] is List && (args[key] as List).isNotEmpty,
        )) {
      throw AgentArgumentException(
        alternatives.join(' / '),
        alternatives.any(args.containsKey) ? 'out_of_range' : 'missing_field',
        '请至少提供一个非空的操作数组',
      );
    }
    return args;
  }

  /// Rows that already report independent results are validated at dispatch.
  static AgentJson _checkedRow(
    String name,
    String batch,
    int index,
    Object? value,
  ) {
    final field = '$batch[${index + 1}]';
    final parameters = _parameters(name).first;
    final spec = (parameters['properties'] as Map)[batch]['items'] as Map;
    _checkValue(value, spec, field, name: name);
    return agentObject(value);
  }

  static const _typeLabels = {
    'string': '字符串',
    'integer': '整数',
    'boolean': '布尔值 true 或 false',
    'object': '对象',
    'array': '数组',
  };

  static bool _matchesType(Object? value, Object? type) => switch (type) {
    'string' => value is String,
    'integer' => value is int,
    'boolean' => value is bool,
    'object' => value is Map,
    'array' => value is List,
    _ => true,
  };

  static void _checkValue(
    Object? value,
    Map spec,
    String field, {
    required String name,
    String? rowValidated,
  }) {
    final alternatives = spec['anyOf'];
    if (alternatives is List) {
      for (final option in alternatives.cast<Map>()) {
        if (_matchesType(value, option['type'])) {
          _checkValue(value, option, field, name: name);
          return;
        }
      }
      final types = alternatives.map((option) => _typeLabels[option['type']]);
      throw AgentArgumentException(
        field,
        'type_mismatch',
        '请提供${types.join('或')}',
      );
    }

    final type = spec['type'];
    if (!_matchesType(value, type)) {
      throw AgentArgumentException(
        field,
        'type_mismatch',
        '请提供${_typeLabels[type]}',
        code: field == 'cursor'
            ? 'INVALID_CURSOR'
            : name == 'download_start' && field == 'comics'
            ? 'BATCH_TOO_LARGE'
            : 'INVALID_ARGUMENT',
      );
    }
    final choices = spec['enum'];
    if (choices is List && !choices.contains(value)) {
      throw AgentArgumentException(
        field,
        'invalid_enum',
        '请选择 ${choices.join('、')} 中的一项',
      );
    }

    final (size, min, max, unit) = switch (value) {
      int() => (value, spec['minimum'], spec['maximum'], ''),
      String() => (value.length, spec['minLength'], spec['maxLength'], '字符'),
      List() => (value.length, spec['minItems'], spec['maxItems'], '项'),
      _ => (0, null, null, ''),
    };
    if ((min is int && size < min) || (max is int && size > max)) {
      final range = min == null
          ? '最多 $max'
          : max == null
          ? '至少 $min'
          : '$min 至 $max';
      final batchTooLarge =
          field == 'comics' &&
              (name == 'download_start' || max is int && size > max) ||
          max is int && size > max && (field == 'pages' || field == 'covers');
      throw AgentArgumentException(
        field,
        'out_of_range',
        '请提供 $range${unit.isEmpty ? '' : ' $unit'}${batchTooLarge ? '，超出时请分批' : ''}',
        code: batchTooLarge ? 'BATCH_TOO_LARGE' : 'INVALID_ARGUMENT',
      );
    }
    if (value is List && spec['items'] is Map) {
      for (final (index, item) in value.indexed) {
        _checkValue(
          item,
          spec['items'] as Map,
          '$field[${index + 1}]',
          name: name,
        );
      }
    }
    if (value is! Map) return;

    final properties = spec['properties'] as Map? ?? const {};
    final requiredFields = spec['required'] as List? ?? const [];
    String path(Object? key) => field.isEmpty ? '$key' : '$field.$key';
    for (final key in requiredFields) {
      if (!value.containsKey(key)) {
        throw AgentArgumentException(path(key), 'missing_field', '请补充此必填字段');
      }
    }
    final additional = spec['additionalProperties'];
    for (final entry in value.entries) {
      final key = entry.key;
      final child = properties[key] ?? additional;
      if (child == false) {
        throw AgentArgumentException(
          path(key),
          'unknown_field',
          '请删除此字段${properties.isEmpty ? '' : '，可用字段为 ${properties.keys.join('、')}'}',
        );
      }
      // A null optional value can still use existing tool-specific defaults.
      if (child is! Map ||
          entry.value == null && !requiredFields.contains(key)) {
        continue;
      }
      final childSpec = field.isEmpty && key == rowValidated
          ? (Map.of(child)
              ..remove('items')
              ..remove('additionalProperties'))
          : child;
      _checkValue(entry.value, childSpec, path(key), name: name);
    }
  }
}
