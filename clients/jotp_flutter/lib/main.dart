import 'dart:async';

// Use the SDK renderer so the Apple clients can build with the bundled UI.
// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/apple_layout.dart';
import 'src/apple_vault.dart';
import 'src/dialogs.dart';
import 'src/models.dart';
import 'src/otp.dart';
import 'src/vault.dart';
import 'src/vault_storage.dart';

void main() => runApp(const JotpApp());

class JotpApp extends StatelessWidget {
  const JotpApp({super.key, this.openStore = createAppleVault});

  final Future<VaultStore> Function() openStore;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff008878),
        brightness: brightness,
      ),
      useMaterial3: true,
    );
    return MaterialApp(
      title: 'JOTP',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      builder: (context, child) {
        final platform = Theme.of(context).platform;
        return platform == TargetPlatform.iOS ||
                platform == TargetPlatform.macOS
            ? AppleSurface(
                desktop: platform == TargetPlatform.macOS,
                child: child!,
              )
            : child!;
      },
      home: _VaultScreen(openStore: openStore),
    );
  }
}

class _VaultScreen extends StatefulWidget {
  const _VaultScreen({required this.openStore});

  final Future<VaultStore> Function() openStore;

  @override
  State<_VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<_VaultScreen>
    with WidgetsBindingObserver {
  final _clock = ValueNotifier(DateTime.now());
  final _hotp = <String, ({int next, String secret, String code})>{};
  Timer? _timer;
  JotpVault? _vault;
  VaultProblem? _problem;
  bool _loading = true;
  int _pending = 0;
  Future<void> _actions = Future.value();
  String _filter = '';

  bool get _busy => _loading || _pending != 0;
  bool get _iphone => Theme.of(context).platform == TargetPlatform.iOS;
  bool get _desktop => Theme.of(context).platform == TargetPlatform.macOS;
  bool get _apple => _iphone || _desktop;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      _clock.value = DateTime.now();
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clock.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _vault?.state.automatic == true) {
      unawaited(_sync());
    }
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final vault = JotpVault(await widget.openStore());
      await vault.initialize();
      if (!mounted) return;
      setState(() {
        _vault = vault;
        _loading = false;
        _problem = null;
      });
      if (vault.state.automatic && vault.state.connection != null) {
        await _sync();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _problem = error is VaultException
            ? error.problem
            : VaultProblem.storage;
      });
    }
  }

  Future<void> _run(
    Future<void> Function(JotpVault vault) action, {
    bool syncAfter = false,
  }) async {
    final vault = _vault;
    if (vault == null || !mounted) return;
    setState(() => _pending++);
    _actions = _actions.then((_) async {
      if (mounted) setState(() => _problem = null);
      try {
        await action(vault);
        if (syncAfter &&
            vault.state.automatic &&
            vault.state.connection != null) {
          await vault.synchronize();
        }
      } catch (error) {
        if (mounted) {
          setState(() {
            _problem = error is VaultException
                ? error.problem
                : VaultProblem.storage;
          });
        }
      } finally {
        if (mounted) setState(() => _pending--);
      }
    });
    await _actions;
  }

  Future<void> _sync() async {
    if (!_busy && _vault?.state.connection != null) {
      await _run((vault) => vault.synchronize());
    }
  }

  Future<void> _settings() async {
    final state = _vault?.state;
    if (state == null) return;
    final action = await _form<ConnectionAction>(
      (_) => ConnectionDialog(
        connection: state.connection,
        automatic: state.automatic,
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case SaveConnection():
        await _run(
          (vault) =>
              vault.connect(action.connection, automatic: action.automatic),
        );
      case Disconnect():
        await _run((vault) => vault.disconnect());
      case SetAutomatic():
        await _run(
          (vault) => vault.setAutomatic(action.enabled),
          syncAfter: true,
        );
    }
  }

  Future<void> _edit([String? id]) async {
    final entry = id == null ? null : _vault?.state.entries[id];
    if (id != null && entry == null) return;
    final edited = await _form<OtpEntry>((_) => EntryDialog(entry: entry));
    if (edited != null && mounted) {
      await _run(
        (vault) => vault.saveEntry(id ?? newEntryId(), edited, basedOn: entry),
        syncAfter: true,
      );
    }
  }

  Future<T?> _form<T>(WidgetBuilder builder) {
    if (_iphone) {
      return showCupertinoModalPopup<T>(
        context: context,
        builder: builder,
        semanticsDismissible: true,
      );
    }
    if (_desktop) {
      return showCupertinoDialog<T>(
        context: context,
        builder: builder,
        barrierDismissible: true,
      );
    }
    return showDialog<T>(context: context, builder: builder);
  }

  Future<void> _delete(String id, OtpEntry entry) async {
    final confirmed = await _confirm(
      '删除账户',
      '删除「${entry.title}」？连接的其他设备会在同步后移除此条目。',
      '取消',
      '删除',
      destructive: true,
    );
    if (confirmed == true && mounted) {
      await _run((vault) => vault.deleteEntry(id), syncAfter: true);
    }
  }

  Future<void> _resolve(String id, EntryConflict conflict) async {
    final local = _vault?.state.entries[id];
    final choice = await _confirm(
      '选择保留的版本',
      '本机  ${local?.title ?? '已删除'}\n云端  ${conflict.cloud?.title ?? '已删除'}',
      '保留本机',
      '使用云端',
    );
    if (choice != null && mounted) {
      await _run((vault) async {
        await vault.resolveConflict(id, useCloud: choice);
        await vault.synchronize();
      });
    }
  }

  Future<bool?> _confirm(
    String title,
    String message,
    String left,
    String right, {
    bool destructive = false,
  }) {
    if (_apple) {
      return showCupertinoDialog<bool>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            CupertinoDialogAction(
              onPressed: () =>
                  Navigator.pop(context, destructive ? null : false),
              child: Text(left),
            ),
            CupertinoDialogAction(
              isDefaultAction: !destructive,
              isDestructiveAction: destructive,
              onPressed: () => Navigator.pop(context, true),
              child: Text(right),
            ),
          ],
        ),
      );
    }
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, destructive ? null : false),
            child: Text(left),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(right),
          ),
        ],
      ),
    );
  }

  Future<void> _nextCode(String id) => _run((vault) async {
    final current = vault.state.entries[id];
    if (current == null || !current.counterBased) return;
    if (current.counter == maxSyncInteger || !isValidOtpSecret(current)) {
      throw const VaultException(VaultProblem.protocol);
    }
    final code = generateOtp(current, DateTime.now());
    await vault.saveEntry(id, current.withCounter(current.counter + 1));
    _hotp[id] = (next: current.counter + 1, secret: current.secret, code: code);
  }, syncAfter: true);

  Future<void> _copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    if (_apple) {
      if (_iphone) await HapticFeedback.selectionClick();
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制验证码'), duration: Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _vault?.state;
    if (_apple) {
      return AppleVault(
        desktop: _desktop,
        vault: state,
        entries: state == null ? const [] : _filteredEntries(state),
        busy: _busy,
        problem: _problem,
        clock: _clock,
        codeAt: _codeAt,
        onSearch: (value) => setState(() => _filter = value),
        onRetry: _load,
        onSettings: _settings,
        onSync: _sync,
        onEdit: _edit,
        onDelete: _delete,
        onResolve: _resolve,
        onGenerate: _nextCode,
        onCopy: _copy,
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('JOTP'),
        actions: [
          if (state?.connection != null)
            IconButton(
              tooltip: '立即同步',
              onPressed: _busy ? null : _sync,
              icon: const Icon(Icons.sync_rounded),
            ),
          IconButton(
            tooltip: '同步设置',
            onPressed: _busy || state == null ? null : _settings,
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 8),
        ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      floatingActionButton: state == null
          ? null
          : FloatingActionButton(
              tooltip: '添加账户',
              onPressed: _busy ? null : () => _edit(),
              child: const Icon(Icons.add_rounded),
            ),
      body: state == null
          ? Center(
              child: _problem == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(problemText(_problem!)),
                        TextButton(
                          onPressed: _busy ? null : _load,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
            )
          : _accounts(state),
    );
  }

  List<MapEntry<String, OtpEntry>> _filteredEntries(VaultSnapshot state) {
    final query = _filter.trim().toLowerCase();
    return state.entries.entries
        .where(
          (item) => '${item.value.issuer} ${item.value.account}'
              .toLowerCase()
              .contains(query),
        )
        .toList()
      ..sort((left, right) {
        if (left.value.pinned != right.value.pinned) {
          return left.value.pinned ? -1 : 1;
        }
        return left.value.title.toLowerCase().compareTo(
          right.value.title.toLowerCase(),
        );
      });
  }

  Widget _accounts(VaultSnapshot state) {
    final colors = Theme.of(context).colorScheme;
    final entries = _filteredEntries(state);
    final host = state.connection?.endpoint.host;
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (host != null || _problem != null)
                Card(
                  child: ListTile(
                    leading: Icon(
                      _problem == null
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_off_outlined,
                    ),
                    title: Text(
                      _problem == null ? host! : problemText(_problem!),
                    ),
                    subtitle: state.lastSyncedAt == null || _problem != null
                        ? null
                        : Text('上次同步  ${_timestamp(state.lastSyncedAt!)}'),
                  ),
                ),
              for (final conflict in state.conflicts.entries)
                Card(
                  color: colors.tertiaryContainer,
                  child: ListTile(
                    leading: const Icon(Icons.sync_problem_outlined),
                    title: Text(
                      state.entries[conflict.key]?.title ??
                          conflict.value.cloud?.title ??
                          '已删除账户',
                    ),
                    subtitle: const Text('两端都有修改'),
                    trailing: TextButton(
                      onPressed: _busy
                          ? null
                          : () => _resolve(conflict.key, conflict.value),
                      child: const Text('处理冲突'),
                    ),
                  ),
                ),
              if (state.entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 64),
                  child: Column(
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 48,
                        color: colors.primary,
                      ),
                      const SizedBox(height: 16),
                      const Text('还没有账户'),
                      if (host == null)
                        TextButton(
                          onPressed: _busy ? null : _settings,
                          child: const Text('连接 Cloudflare Worker'),
                        ),
                    ],
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: TextField(
                    onChanged: (value) => setState(() => _filter = value),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      labelText: '搜索账户',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                if (entries.isEmpty) const Center(child: Text('没有匹配的账户')),
                for (final item in entries) _entryCard(item.key, item.value),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String? _codeAt(String id, OtpEntry entry, DateTime now) {
    if (!isValidOtpSecret(entry)) return null;
    if (!entry.counterBased) return generateOtp(entry, now);
    final generated = _hotp[id];
    return generated?.next == entry.counter && generated?.secret == entry.secret
        ? generated?.code
        : null;
  }

  Widget _entryCard(String id, OtpEntry entry) {
    final theme = Theme.of(context);
    return ValueListenableBuilder(
      valueListenable: _clock,
      builder: (context, now, _) {
        final valid = isValidOtpSecret(entry);
        final code = _codeAt(id, entry, now);
        final remaining = entry.period - otpSeconds(now) % entry.period;
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (entry.pinned)
                      const Padding(
                        padding: EdgeInsets.only(right: 7),
                        child: Icon(Icons.push_pin_outlined, size: 16),
                      ),
                    Expanded(
                      child: Text(
                        entry.title,
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    PopupMenuButton<String>(
                      enabled: !_busy,
                      tooltip: '账户操作',
                      onSelected: (action) =>
                          action == 'edit' ? _edit(id) : _delete(id, entry),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('编辑')),
                        PopupMenuItem(value: 'delete', child: Text('删除')),
                      ],
                    ),
                  ],
                ),
                if (entry.issuer.isNotEmpty && entry.account.isNotEmpty)
                  Text(
                    entry.account,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                Row(
                  children: [
                    if (entry.counterBased && valid)
                      TextButton(
                        onPressed: _busy ? null : () => _nextCode(id),
                        child: const Text('生成验证码'),
                      ),
                    if (code != null)
                      Flexible(
                        child: Text(
                          code,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                    if (!valid) const Text('密钥格式无效'),
                    if (code != null)
                      IconButton(
                        tooltip: '复制验证码',
                        onPressed: () => _copy(code),
                        icon: const Icon(Icons.content_copy_outlined),
                      ),
                  ],
                ),
                if (valid && !entry.counterBased)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: LinearProgressIndicator(
                      value: remaining / entry.period,
                      semanticsLabel: '验证码剩余 $remaining 秒',
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _timestamp(int millis) {
  final time = DateTime.fromMillisecondsSinceEpoch(millis);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.month} 月 ${time.day} 日 ${two(time.hour)}:${two(time.minute)}';
}
