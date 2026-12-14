import 'package:flutter/material.dart';
import 'package:rose_ext/rose_ext.dart';
import 'package:rose_ext/ui.dart';

import '../l10n.dart';

class ListPager extends StatelessWidget {
  const ListPager(
      {super.key,
      required this.page,
      required this.totalPages,
      required this.onChange,
      this.action,
      this.loading = false});
  final int page;
  final int totalPages;
  final void Function(int) onChange;
  final Widget? action;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = RoseTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              MediaStationL10n.trf('第 {page} / {total} 页', <String, String>{
                'page': '$page',
                'total': '$totalPages',
              }),
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            ),
          ),
          if (loading)
            const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2)),
          if (action != null) action!,
          Tooltip(
            message: MediaStationL10n.t('上一页'),
            child: IconButton(
              icon: const Icon(RoseIcons.arrowBack, size: 18),
              onPressed: !loading && page > 1 ? () => onChange(page - 1) : null,
            ),
          ),
          Tooltip(
            message: MediaStationL10n.t('下一页'),
            child: IconButton(
              icon: const Icon(RoseIcons.chevronRight, size: 18),
              onPressed: !loading && page < totalPages
                  ? () => onChange(page + 1)
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
