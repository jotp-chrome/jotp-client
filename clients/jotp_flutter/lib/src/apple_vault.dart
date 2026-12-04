import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show LinearProgressIndicator, Tooltip;

import 'dialogs.dart';
import 'apple_layout.dart';
import 'models.dart';
import 'otp.dart';
import 'vault.dart';

class AppleVault extends StatefulWidget {
  const AppleVault({
    super.key,
    required this.desktop,
    required this.vault,
    required this.entries,
    required this.busy,
    required this.problem,
    required this.clock,
    required this.codeAt,
    required this.onSearch,
    required this.onRetry,
    required this.onSettings,
    required this.onSync,
    required this.onEdit,
    required this.onDelete,
    required this.onResolve,
    required this.onGenerate,
    required this.onCopy,
  });

  final bool desktop;
  final VaultSnapshot? vault;
  final List<MapEntry<String, OtpEntry>> entries;
  final bool busy;
  final VaultProblem? problem;
  final ValueListenable<DateTime> clock;
  final String? Function(String id, OtpEntry entry, DateTime time) codeAt;
  final ValueChanged<String> onSearch;
  final VoidCallback onRetry;
  final VoidCallback onSettings;
  final VoidCallback onSync;
  final void Function([String? id]) onEdit;
  final void Function(String id, OtpEntry entry) onDelete;
  final void Function(String id, EntryConflict conflict) onResolve;
  final ValueChanged<String> onGenerate;
  final Future<void> Function(String code) onCopy;

  @override
  State<AppleVault> createState() => _AppleVaultState();
}

class _AppleVaultState extends State<AppleVault> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _desktopFocus = FocusNode();
  String? _selection;
  String? _copied;
  Timer? _feedback;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _desktopFocus.dispose();
    _feedback?.cancel();
    super.dispose();
  }

  void _back() => setState(() => _selection = null);

  void _toolbarAction(String action) {
    if (action == 'back') {
      _back();
    } else if (widget.vault != null && !widget.busy) {
      switch (action) {
        case 'settings':
          widget.onSettings();
        case 'sync':
          widget.onSync();
        case 'add':
          widget.onEdit();
      }
    }
  }

  Future<void> _copy(String id, String code) async {
    await widget.onCopy(code);
    if (!mounted) return;
    _feedback?.cancel();
    setState(() => _copied = id);
    _feedback = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  Widget _iconButton(String label, IconData icon, VoidCallback? action) {
    return Tooltip(
      message: label,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: Size.square(widget.desktop ? 34 : 44),
        onPressed: action,
        child: Icon(icon, size: 21, semanticLabel: label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final chrome = AppleChrome.of(context);
    final vault = widget.vault;
    final selected = vault?.entries[_selection];
    final ready = vault != null;
    final enabled = ready && !widget.busy;
    final connected = vault?.connection != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final safe = Rect.fromLTRB(
          media.padding.left,
          media.padding.top,
          constraints.maxWidth - media.padding.right,
          math.max(
            media.padding.top,
            constraints.maxHeight -
                math.max(media.padding.bottom, media.viewInsets.bottom),
          ),
        );
        final panes = vaultPanes(
          safe,
          media.displayFeatures,
          chrome?.regularWidth,
          desktop: widget.desktop,
        );
        final split = panes.detail != null;
        final back = !split && selected != null;
        chrome?.configureToolbar({
          'ready': ready,
          'busy': widget.busy,
          'connected': connected,
          'visible': ModalRoute.of(context)?.isCurrent ?? true,
          'back': back,
        }, _toolbarAction);
        final native = chrome?.hasNativeToolbar == true;
        final fallback = native ? 0.0 : 44.0;
        Rect withToolbar(Rect rect) => rect.top == panes.list.top
            ? Rect.fromLTRB(
                rect.left,
                (rect.top + fallback).clamp(rect.top, rect.bottom),
                rect.right,
                rect.bottom,
              )
            : rect;
        final selectedId = selected != null
            ? _selection
            : widget.entries.firstOrNull?.key;
        final detail =
            selected ??
            (selectedId == null ? null : vault?.entries[selectedId]);

        final layout = ColoredBox(
          color: CupertinoColors.systemGroupedBackground.resolveFrom(context),
          child: Stack(
            children: [
              if (!native)
                Positioned(
                  top: panes.list.top,
                  left: panes.list.left,
                  right: constraints.maxWidth - panes.list.right,
                  height: fallback,
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    removeLeft: true,
                    removeRight: true,
                    child: CupertinoNavigationBar(
                      middle: const Text('JOTP'),
                      leading: back
                          ? _iconButton('返回账户', CupertinoIcons.back, _back)
                          : null,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (connected)
                            _iconButton(
                              '立即同步',
                              CupertinoIcons.arrow_clockwise,
                              enabled ? widget.onSync : null,
                            ),
                          _iconButton(
                            '同步设置',
                            CupertinoIcons.gear_alt,
                            enabled ? widget.onSettings : null,
                          ),
                          _iconButton(
                            '添加账户',
                            CupertinoIcons.add,
                            enabled ? () => widget.onEdit() : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Positioned.fromRect(
                rect: withToolbar(panes.list),
                child: ClipRect(
                  child: vault == null
                      ? _loading()
                      : back
                      ? _details(_selection!, selected)
                      : _accounts(vault, split, selectedId),
                ),
              ),
              if (split)
                Positioned.fromRect(
                  rect: withToolbar(panes.detail!),
                  child: ClipRect(
                    child: selectedId == null || detail == null
                        ? const Center(child: Text('选择账户'))
                        : _details(selectedId, detail),
                  ),
                ),
              if (split && widget.desktop)
                Positioned(
                  left: panes.list.right,
                  top: panes.list.top,
                  width: 1,
                  height: panes.list.height,
                  child: ColoredBox(
                    color: CupertinoColors.separator.resolveFrom(context),
                  ),
                ),
            ],
          ),
        );
        if (!widget.desktop) return layout;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () =>
                _find(back),
          },
          child: Focus(
            focusNode: _desktopFocus,
            autofocus: true,
            child: layout,
          ),
        );
      },
    );
  }

  void _find(bool showingDetail) {
    if (widget.vault?.entries.isEmpty != false) return;
    if (showingDetail) {
      _back();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    } else {
      _searchFocus.requestFocus();
    }
  }

  Widget _loading() {
    return Center(
      child: widget.problem == null
          ? const CupertinoActivityIndicator()
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(problemText(widget.problem!), textAlign: TextAlign.center),
                CupertinoButton(
                  onPressed: widget.onRetry,
                  child: const Text('重试'),
                ),
              ],
            ),
    );
  }

  Widget _accounts(VaultSnapshot vault, bool split, String? selectedId) {
    final entries = widget.entries;
    final host = vault.connection?.endpoint.host;
    final problem = widget.problem;
    return CustomScrollView(
      key: const PageStorageKey('apple-account-list'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (host != null || problem != null)
                  CupertinoListSection.insetGrouped(
                    margin: EdgeInsets.zero,
                    children: [
                      CupertinoListTile(
                        leading: widget.busy
                            ? const CupertinoActivityIndicator()
                            : Icon(
                                problem == null
                                    ? CupertinoIcons.cloud
                                    : CupertinoIcons.exclamationmark_circle,
                              ),
                        title: Text(
                          problem == null ? host! : problemText(problem),
                          maxLines: 3,
                        ),
                        subtitle: problem == null && vault.lastSyncedAt != null
                            ? Text('上次同步 ${_shortTime(vault.lastSyncedAt!)}')
                            : null,
                        onTap: widget.busy ? null : widget.onSettings,
                      ),
                    ],
                  ),
                for (final conflict in vault.conflicts.entries)
                  CupertinoListTile(
                    title: Text(
                      vault.entries[conflict.key]?.title ??
                          conflict.value.cloud?.title ??
                          '已删除账户',
                    ),
                    subtitle: const Text('两端都有修改'),
                    trailing: const Text('处理冲突'),
                    onTap: widget.busy
                        ? null
                        : () => widget.onResolve(conflict.key, conflict.value),
                  ),
                if (vault.entries.isEmpty) ...[
                  const SizedBox(height: 36),
                  const Center(child: Text('还没有账户')),
                  if (host == null)
                    CupertinoButton(
                      onPressed: widget.busy ? null : widget.onSettings,
                      child: const Text('连接 Cloudflare Worker'),
                    ),
                ] else ...[
                  const SizedBox(height: 10),
                  CupertinoSearchTextField(
                    controller: _search,
                    focusNode: _searchFocus,
                    placeholder: '搜索账户',
                    onChanged: widget.onSearch,
                  ),
                  if (entries.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 30),
                      child: Center(child: Text('没有匹配的账户')),
                    ),
                ],
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          sliver: SliverList.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final item = entries[index];
              return ClipRRect(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(index == 0 ? 14 : 0),
                  bottom: Radius.circular(index == entries.length - 1 ? 14 : 0),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: index == entries.length - 1
                        ? null
                        : Border(
                            bottom: BorderSide(
                              color: CupertinoColors.separator.resolveFrom(
                                context,
                              ),
                              width: .5,
                            ),
                          ),
                  ),
                  child: CupertinoListTile(
                    backgroundColor: split && item.key == selectedId
                        ? CupertinoColors.tertiarySystemFill.resolveFrom(
                            context,
                          )
                        : CupertinoColors.secondarySystemGroupedBackground
                              .resolveFrom(context),
                    title: Text(item.value.title),
                    subtitle:
                        item.value.issuer.isNotEmpty &&
                            item.value.account.isNotEmpty
                        ? Text(item.value.account)
                        : null,
                    trailing: split
                        ? const CupertinoListTileChevron()
                        : _compactCode(item),
                    onTap: () {
                      if (widget.desktop) {
                        _desktopFocus.requestFocus();
                      } else {
                        _searchFocus.unfocus();
                      }
                      setState(() => _selection = item.key);
                    },
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _compactCode(MapEntry<String, OtpEntry> item) {
    return ValueListenableBuilder(
      valueListenable: widget.clock,
      builder: (context, now, _) {
        final code = widget.codeAt(item.key, item.value, now);
        if (code == null) return const CupertinoListTileChevron();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              code,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.2),
              style: _codeStyle(context, 16),
            ),
            _iconButton(
              _copied == item.key ? '已复制验证码' : '复制验证码',
              _copied == item.key
                  ? CupertinoIcons.check_mark
                  : CupertinoIcons.doc_on_doc,
              () => _copy(item.key, code),
            ),
          ],
        );
      },
    );
  }

  Widget _details(String id, OtpEntry entry) {
    final color = CupertinoColors.secondarySystemGroupedBackground.resolveFrom(
      context,
    );
    final details = ListView(
      key: ValueKey('apple-otp-detail-$id'),
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          entry.title,
          style: CupertinoTheme.of(context).textTheme.navLargeTitleTextStyle,
        ),
        if (entry.issuer.isNotEmpty && entry.account.isNotEmpty)
          Text(
            entry.account,
            style: TextStyle(
              color: CupertinoColors.secondaryLabel.resolveFrom(context),
            ),
          ),
        const SizedBox(height: 16),
        DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ValueListenableBuilder(
              valueListenable: widget.clock,
              builder: (context, now, _) {
                final code = widget.codeAt(id, entry, now);
                final valid = isValidOtpSecret(entry);
                final remaining = entry.period - otpSeconds(now) % entry.period;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (code != null)
                      FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: Text(code, style: _codeStyle(context, 38)),
                      ),
                    if (valid && !entry.counterBased) ...[
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value: remaining / entry.period,
                        minHeight: 3,
                        borderRadius: BorderRadius.circular(2),
                        backgroundColor: CupertinoColors.systemFill.resolveFrom(
                          context,
                        ),
                        color: CupertinoTheme.of(context).primaryColor,
                        semanticsLabel: '验证码剩余 $remaining 秒',
                      ),
                    ],
                    if (!valid) const Text('密钥格式无效'),
                    if (code != null) ...[
                      const SizedBox(height: 14),
                      CupertinoButton.filled(
                        onPressed: () => _copy(id, code),
                        child: Text(_copied == id ? '已复制' : '复制验证码'),
                      ),
                    ],
                    if (valid && entry.counterBased)
                      CupertinoButton(
                        onPressed: widget.busy
                            ? null
                            : () => widget.onGenerate(id),
                        child: const Text('生成验证码'),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        CupertinoListSection.insetGrouped(
          margin: EdgeInsets.zero,
          children: [
            CupertinoListTile(
              title: const Text('编辑账户'),
              trailing: const CupertinoListTileChevron(),
              onTap: widget.busy ? null : () => widget.onEdit(id),
            ),
            CupertinoListTile(
              title: Text(
                '删除账户',
                style: TextStyle(
                  color: CupertinoColors.systemRed.resolveFrom(context),
                ),
              ),
              onTap: widget.busy ? null : () => widget.onDelete(id, entry),
            ),
          ],
        ),
      ],
    );
    if (!widget.desktop) return details;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: details,
      ),
    );
  }

  TextStyle _codeStyle(BuildContext context, double size) => TextStyle(
    color: CupertinoTheme.of(context).primaryColor,
    fontFeatures: const [FontFeature.tabularFigures()],
    fontSize: size,
    fontWeight: FontWeight.w600,
  );
}

String _shortTime(int millis) {
  final date = DateTime.fromMillisecondsSinceEpoch(millis);
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '${date.month}/${date.day} $hour:$minute';
}
