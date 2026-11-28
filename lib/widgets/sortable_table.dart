// جدول قابل للفرز — المرحلة 3.
//
// رؤوس أعمدة قابلة للنقر للفرز (تصاعدي/تنازلي)، صف الرأس مثبّت خارج
// التمرير العمودي للصفوف، تمرير أفقي للنوافذ الضيقة، وصفوف مخططة.
// يحتاج ارتفاعاً محدوداً من الأب (Expanded أو SizedBox) لأن الصفوف
// تتمرير داخل Card بينما يبقى الرأس ثابتاً.
// الفرز يتم على الصفوف المحمّلة حالياً في الشاشة؛ الشاشات المرقّمة
// (50 صفاً) تفرز الصفحة المحمّلة فقط — الفرز على كامل الجدول في
// قاعدة البيانات عمل لاحق.
import 'package:flutter/material.dart';

import '../core/theme.dart';

/// عمود في [SortableTable].
class SortableColumn {
  const SortableColumn({
    required this.label,
    required this.sortKey,
    this.numeric = false,
  });

  /// عنوان العمود الظاهر.
  final String label;

  /// مفتاح الفرز — يمرَّر إلى [SortableTable.onSort] مع الاتجاه.
  final String sortKey;

  /// محاذاة رقمية (يسار في RTL).
  final bool numeric;
}

/// صف في [SortableTable]: خلايا ودجتات، مع رد فعل عند النقر.
class SortableRow {
  const SortableRow({required this.cells, this.onTap});

  /// خلية لكل عمود.
  final List<Widget> cells;

  /// يفتح التفاصيل عند النقر على الصف.
  final VoidCallback? onTap;
}

/// جدول موحد: رأس مثبّت + فرز بالنقر + تمرير أفقي + صفوف مخططة.
class SortableTable extends StatelessWidget {
  const SortableTable({
    super.key,
    required this.columns,
    required this.rows,
    this.sortKey,
    this.sortAscending = true,
    this.onSort,
    this.scrollController,
    this.minTableWidth = 560,
  });

  final List<SortableColumn> columns;
  final List<SortableRow> rows;

  /// مفتاح العمود المفروز حالياً (null = بلا فرز).
  final String? sortKey;

  final bool sortAscending;

  /// يُستدعى عند النقر على رأس عمود: (مفتاح العمود، تصاعدي؟).
  final void Function(String sortKey, bool ascending)? onSort;

  /// متحكم التمرير العمودي للصفوف (للتحميل الكسول في الشاشات).
  final ScrollController? scrollController;

  /// الحد الأدنى لعرض الجدول قبل بدء التمرير الأفقي.
  final double minTableWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tableWidth = constraints.maxWidth.isFinite
            ? (constraints.maxWidth < minTableWidth
                ? minTableWidth
                : constraints.maxWidth)
            : minTableWidth;
        return Card(
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(context),
                  const Divider(height: 1),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: scrollController,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...rows.asMap().entries.map((entry) {
                            final index = entry.key;
                            final row = entry.value;
                            final striped = index.isOdd;
                            return InkWell(
                              onTap: row.onTap,
                              child: Container(
                                color: striped
                                    ? AppColors.ivory
                                    : AppColors.surface,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.card,
                                  vertical: AppSpacing.gap,
                                ),
                                child: Row(
                                  children: [
                                    for (var i = 0; i < columns.length; i++)
                                      Expanded(
                                        child: Align(
                                          alignment: columns[i].numeric
                                              ? Alignment.centerLeft
                                              : Alignment.centerRight,
                                          child: row.cells[i],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      color: AppColors.ivory,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.card,
        vertical: AppSpacing.gap,
      ),
      child: Row(
        children: columns.map((column) {
          final active = sortKey == column.sortKey;
          final icon = active
              ? Icon(
                  sortAscending
                      ? Icons.arrow_upward
                      : Icons.arrow_downward,
                  size: 16,
                  color: AppColors.primary,
                )
              : const Icon(
                  Icons.unfold_more,
                  size: 16,
                  color: AppColors.muted,
                );
          return Expanded(
            child: InkWell(
              onTap: onSort == null
                  ? null
                  : () => onSort!(
                        column.sortKey,
                        active ? !sortAscending : true,
                      ),
              child: Row(
                mainAxisAlignment: column.numeric
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      column.label,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(color: AppColors.primary),
                    ),
                  ),
                  const SizedBox(width: 4),
                  icon,
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
