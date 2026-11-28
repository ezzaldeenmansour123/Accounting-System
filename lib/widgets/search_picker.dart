import 'dart:async';

import 'package:flutter/material.dart';

import 'data_helpers.dart';
import '../core/theme.dart';

/// حوار اختيار قابل للبحث — بديل القوائم المنسدلة التي كانت تحمل كل
/// الصفوف دفعة واحدة (آلاف الأصناف/العملاء = تجميد عند الفتح).
///
/// كل كتابة في حقل البحث تستعلم الخدمة بحد أقصى [pageSize] صفاً عبر
/// بحث ببادئة مفهرس، والنتائج تُعرض في ListView.builder كسولة.
/// يُرجع الصف المختار كاملاً، أو null عند الإلغاء.
/// إن أُعطي [allowNoneLabel] يظهر خيار «بدون» أولاً ويُرجع صفاً
/// فيه id = null.
class SearchPicker {
  static Future<Map<String, Object?>?> show({
    required BuildContext context,
    required String title,
    required String searchHint,
    required Future<List<Map<String, Object?>>> Function(String query)
        search,
    List<String> subtitleKeys = const <String>['category', 'phone'],
    String? allowNoneLabel,
    int pageSize = 30,
  }) {
    return showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => _SearchPickerDialog(
        title: title,
        searchHint: searchHint,
        search: search,
        subtitleKeys: subtitleKeys,
        allowNoneLabel: allowNoneLabel,
        pageSize: pageSize,
      ),
    );
  }
}

class _SearchPickerDialog extends StatefulWidget {
  const _SearchPickerDialog({
    required this.title,
    required this.searchHint,
    required this.search,
    required this.subtitleKeys,
    required this.allowNoneLabel,
    required this.pageSize,
  });

  final String title;
  final String searchHint;
  final Future<List<Map<String, Object?>>> Function(String query) search;
  final List<String> subtitleKeys;
  final String? allowNoneLabel;
  final int pageSize;

  @override
  State<_SearchPickerDialog> createState() => _SearchPickerDialogState();
}

class _SearchPickerDialogState extends State<_SearchPickerDialog> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  List<Map<String, Object?>> _results = <Map<String, Object?>>[];
  bool _searching = false;
  bool _searched = false;
  int _queryId = 0;

  @override
  void initState() {
    super.initState();
    _runSearch('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _runSearch(text.trim());
    });
  }

  Future<void> _runSearch(String query) async {
    final int id = ++_queryId;
    setState(() {
      _searching = true;
    });
    try {
      final List<Map<String, Object?>> results =
          await widget.search(query);
      if (!mounted || id != _queryId) {
        return;
      }
      setState(() {
        _results = results;
        _searching = false;
        _searched = true;
      });
    } catch (_) {
      if (!mounted || id != _queryId) {
        return;
      }
      setState(() {
        _results = <Map<String, Object?>>[];
        _searching = false;
        _searched = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final String? allowNoneLabel = widget.allowNoneLabel;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: double.maxFinite,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              decoration: InputDecoration(
                hintText: widget.searchHint,
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onChanged: _onQueryChanged,
            ),
            const SizedBox(height: AppSpacing.card),
            if (_searching) const LinearProgressIndicator(),
            Expanded(
              child: _results.isEmpty && _searched && !_searching
                  ? const Center(child: Text('لا توجد نتائج مطابقة'))
                  : ListView.builder(
                      itemCount: _results.length +
                          (allowNoneLabel == null ? 0 : 1),
                      itemBuilder: (context, index) {
                        if (allowNoneLabel != null && index == 0) {
                          return ListTile(
                            leading: const Icon(Icons.remove_circle_outline),
                            title: Text(allowNoneLabel),
                            onTap: () => Navigator.of(context).pop(
                              <String, Object?>{'id': null, 'name': ''},
                            ),
                          );
                        }
                        final int rowIndex =
                            allowNoneLabel == null ? index : index - 1;
                        final Map<String, Object?> row = _results[rowIndex];
                        final String subtitle =
                            rowStr(row, widget.subtitleKeys);
                        return ListTile(
                          title: Text(rowStr(row, ['name'])),
                          subtitle: subtitle.isEmpty
                              ? null
                              : Text(subtitle),
                          onTap: () => Navigator.of(context).pop(row),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
      ],
    );
  }
}
