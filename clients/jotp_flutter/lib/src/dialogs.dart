import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/cupertino.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'connection_qr.dart';
import 'models.dart';
import 'otp.dart';
import 'qr_scan_page.dart';

String problemText(VaultProblem problem) => switch (problem) {
  VaultProblem.address => '请输入 Worker 的 HTTPS 根地址。',
  VaultProblem.credentials => '请检查服务令牌和加密密钥。两者应为不同的 64 位十六进制字符串。',
  VaultProblem.wrongKey => '请填写此 Worker 已使用的加密密钥。',
  VaultProblem.network => '无法连接 Worker，请检查网络后重试。',
  VaultProblem.service => 'Worker 拒绝了请求，请检查地址、服务令牌与部署状态。',
  VaultProblem.protocol => '同步数据校验失败，请检查连接与账户配置。',
  VaultProblem.storage => '无法访问本机的加密账户数据。',
  VaultProblem.entryChanged => '此账户在编辑期间已更新，请重新打开编辑。',
};

sealed class ConnectionAction {
  const ConnectionAction();
}

class SaveConnection extends ConnectionAction {
  const SaveConnection(this.connection, this.automatic);

  final WorkerConnection connection;
  final bool automatic;
}

class SetAutomatic extends ConnectionAction {
  const SetAutomatic(this.enabled);

  final bool enabled;
}

class Disconnect extends ConnectionAction {
  const Disconnect();
}

class ConnectionDialog extends StatefulWidget {
  const ConnectionDialog({super.key, this.connection, required this.automatic});

  final WorkerConnection? connection;
  final bool automatic;

  @override
  State<ConnectionDialog> createState() => _ConnectionDialogState();
}

class _ConnectionDialogState extends State<ConnectionDialog> {
  late final _address = TextEditingController(
    text: widget.connection?.endpoint.origin,
  );
  final _token = TextEditingController();
  final _key = TextEditingController();
  late bool _editing = widget.connection == null;
  late bool _automatic = widget.automatic;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _token.dispose();
    _key.dispose();
    super.dispose();
  }

  void _save() {
    try {
      final connection = WorkerConnection(
        endpoint: _address.text,
        token: _token.text,
        encryptionKey: _key.text,
      );
      Navigator.of(context).pop(SaveConnection(connection, _automatic));
    } on VaultException catch (error) {
      setState(() => _error = problemText(error.problem));
    }
  }

  Future<void> _scan() async {
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScanPage()),
    );
    if (!mounted || value == null) return;
    try {
      final connection = decodeConnectionQr(value);
      setState(() {
        _address.text = connection.endpoint.origin;
        _token.text = connection.token;
        _key.text = connection.encryptionKey;
        _editing = true;
        _error = null;
      });
    } on VaultException catch (error) {
      setState(() => _error = problemText(error.problem));
    } catch (_) {
      setState(() => _error = '二维码不是有效的 JOTP 同步配置。');
    }
  }

  void _showQr() {
    final connection = widget.connection;
    if (connection == null) return;
    final data = encodeConnectionQr(connection);
    if (_isApple(context)) {
      showCupertinoDialog<void>(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('同步配置二维码'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                color: CupertinoColors.white,
                padding: const EdgeInsets.all(12),
                child: QrImageView(data: data, size: 240),
              ),
              const SizedBox(height: 10),
              const Text(
                '包含 Worker 地址、服务令牌和加密密钥，请勿截图分享。',
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('同步配置二维码'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(data: data, size: 240, backgroundColor: Colors.white),
            const SizedBox(height: 10),
            const Text(
              '包含 Worker 地址、服务令牌和加密密钥，请勿截图分享。',
              style: TextStyle(fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isApple(context)) {
      return _AppleForm(
        title: 'Cloudflare 同步',
        submit: _editing ? '连接' : '完成',
        onSubmit: _editing
            ? _save
            : () => Navigator.of(context).pop(SetAutomatic(_automatic)),
        children: [
          if (_editing)
            CupertinoButton(
              onPressed: _scan,
              child: const Text('扫码导入配置'),
            )
          else
            CupertinoButton(
              onPressed: _showQr,
              child: const Text('显示配置二维码'),
            ),
          CupertinoFormSection.insetGrouped(
            children: [
              if (_editing) ...[
                _appleField('Worker 地址', _address, keyboard: TextInputType.url),
                _appleField('服务令牌', _token, secret: true),
                _appleField('加密密钥', _key, secret: true),
              ] else
                CupertinoFormRow(
                  child: Text(widget.connection!.endpoint.origin),
                ),
              CupertinoFormRow(
                prefix: const Text('自动同步'),
                child: CupertinoSwitch(
                  value: _automatic,
                  onChanged: (value) => setState(() => _automatic = value),
                ),
              ),
            ],
          ),
          if (!_editing) ...[
            CupertinoButton(
              onPressed: () => setState(() => _editing = true),
              child: const Text('修改连接'),
            ),
            CupertinoButton(
              onPressed: () => Navigator.of(context).pop(const Disconnect()),
              child: Text(
                '断开连接',
                style: TextStyle(
                  color: CupertinoColors.systemRed.resolveFrom(context),
                ),
              ),
            ),
          ],
          if (_error != null) _appleError(context, _error!),
        ],
      );
    }
    return AlertDialog(
      title: const Text('Cloudflare 同步'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_editing)
              TextButton.icon(
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('扫码导入配置'),
              ),
            if (_editing) ...[
              TextField(
                key: const Key('worker-address'),
                controller: _address,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Worker 地址',
                  hintText: 'https://jotp-sync.example.com',
                ),
              ),
              _secretField('服务令牌', _token),
              _secretField('加密密钥', _key),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ] else
              Text(widget.connection!.endpoint.origin),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('自动同步'),
              value: _automatic,
              onChanged: (value) => setState(() => _automatic = value),
            ),
            if (!_editing)
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: _showQr,
                    icon: const Icon(Icons.qr_code_2),
                    label: const Text('显示配置二维码'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _editing = true),
                    child: const Text('修改连接'),
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.of(context).pop(const Disconnect()),
                    child: const Text('断开连接'),
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _editing
              ? _save
              : () => Navigator.of(context).pop(SetAutomatic(_automatic)),
          child: Text(_editing ? '连接' : '完成'),
        ),
      ],
    );
  }

  Widget _secretField(String label, TextEditingController controller) {
    return TextField(
      controller: controller,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: label),
    );
  }
}

class EntryDialog extends StatefulWidget {
  const EntryDialog({super.key, this.entry});

  final OtpEntry? entry;

  @override
  State<EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<EntryDialog> {
  late final _issuer = TextEditingController(text: widget.entry?.issuer);
  late final _account = TextEditingController(text: widget.entry?.account);
  late final _secret = TextEditingController(text: widget.entry?.secret);
  late final _digits = TextEditingController(
    text: (widget.entry?.digits ?? 6).toString(),
  );
  late final _period = TextEditingController(
    text: (widget.entry?.period ?? 30).toString(),
  );
  late final _counter = TextEditingController(
    text: (widget.entry?.counter ?? 0).toString(),
  );
  late String _type = widget.entry?.type ?? 'totp';
  late String _algorithm = widget.entry?.algorithm ?? 'SHA1';
  late bool _pinned = widget.entry?.pinned ?? false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [
      _issuer,
      _account,
      _secret,
      _digits,
      _period,
      _counter,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    try {
      final entry = parseOtpUri(data?.text ?? '');
      setState(() {
        _issuer.text = entry.issuer;
        _account.text = entry.account;
        _secret.text = entry.secret;
        _digits.text = entry.digits.toString();
        _period.text = entry.period.toString();
        _counter.text = entry.counter.toString();
        _type = entry.type;
        _algorithm = entry.algorithm;
        _error = null;
      });
    } catch (_) {
      setState(() => _error = '剪贴板里没有可导入的 otpauth 链接。');
    }
  }

  void _save() {
    try {
      final entry = OtpEntry.fromJson({
        'issuer': _issuer.text.trim(),
        'account': _account.text.trim(),
        'secret': _secret.text.replaceAll(RegExp(r'\s'), ''),
        'type': _type,
        'algorithm': _algorithm,
        'digits': int.tryParse(_digits.text),
        'period': int.tryParse(_period.text),
        'counter': int.tryParse(_counter.text),
        'pinned': _pinned,
      });
      if (!isValidOtpSecret(entry)) {
        setState(() => _error = '密钥与所选验证码类型不匹配。');
        return;
      }
      Navigator.of(context).pop(entry);
    } on VaultException {
      setState(() => _error = '请检查密钥、位数、周期或计数器。');
    }
  }

  Widget _number(String label, TextEditingController controller) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(labelText: label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final counterBased = _type == 'hotp' || _type == 'hhex';
    if (_isApple(context)) {
      return _AppleForm(
        title: widget.entry == null ? '添加账户' : '编辑账户',
        submit: '保存',
        onSubmit: _save,
        children: [
          CupertinoButton(onPressed: _paste, child: const Text('粘贴 OTP 链接')),
          CupertinoFormSection.insetGrouped(
            children: [
              _appleField('服务', _issuer),
              _appleField('账户', _account),
              _appleField('OTP 密钥', _secret, secret: true),
            ],
          ),
          CupertinoFormSection.insetGrouped(
            children: [
              _appleChoice('类型', _type, const {
                'totp': 'TOTP',
                'hotp': 'HOTP',
                'steam': 'Steam',
                'battle': 'Battle.net',
                'hex': '十六进制 TOTP',
                'hhex': '十六进制 HOTP',
              }, (value) => setState(() => _type = value)),
              _appleChoice('算法', _algorithm, {
                for (final name in otpAlgorithms) name: name,
              }, (value) => setState(() => _algorithm = value)),
              if (_type != 'steam' && _type != 'battle')
                _appleField('位数', _digits, keyboard: TextInputType.number),
              if (counterBased)
                _appleField('计数器', _counter, keyboard: TextInputType.number)
              else
                _appleField('周期（秒）', _period, keyboard: TextInputType.number),
              CupertinoFormRow(
                prefix: const Text('置顶'),
                child: CupertinoSwitch(
                  value: _pinned,
                  onChanged: (value) => setState(() => _pinned = value),
                ),
              ),
            ],
          ),
          if (_error != null) _appleError(context, _error!),
        ],
      );
    }
    return AlertDialog(
      title: Text(widget.entry == null ? '添加账户' : '编辑账户'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextButton.icon(
              onPressed: _paste,
              icon: const Icon(Icons.content_paste_rounded),
              label: const Text('粘贴 OTP 链接'),
            ),
            TextField(
              controller: _issuer,
              decoration: const InputDecoration(labelText: '服务'),
            ),
            TextField(
              controller: _account,
              decoration: const InputDecoration(labelText: '账户'),
            ),
            TextField(
              controller: _secret,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'OTP 密钥'),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey('type-$_type'),
              initialValue: _type,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '类型'),
              items: const [
                DropdownMenuItem(value: 'totp', child: Text('TOTP')),
                DropdownMenuItem(value: 'hotp', child: Text('HOTP')),
                DropdownMenuItem(value: 'steam', child: Text('Steam')),
                DropdownMenuItem(value: 'battle', child: Text('Battle.net')),
                DropdownMenuItem(value: 'hex', child: Text('十六进制 TOTP')),
                DropdownMenuItem(value: 'hhex', child: Text('十六进制 HOTP')),
              ],
              onChanged: (value) => setState(() => _type = value!),
            ),
            DropdownButtonFormField<String>(
              key: ValueKey('algorithm-$_algorithm'),
              initialValue: _algorithm,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '算法'),
              items: otpAlgorithms
                  .map(
                    (algorithm) => DropdownMenuItem(
                      value: algorithm,
                      child: Text(algorithm),
                    ),
                  )
                  .toList(growable: false),
              onChanged: (value) => setState(() => _algorithm = value!),
            ),
            if (_type != 'steam' && _type != 'battle') _number('位数', _digits),
            if (counterBased)
              _number('计数器', _counter)
            else
              _number('周期（秒）', _period),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('置顶'),
              value: _pinned,
              onChanged: (value) => setState(() => _pinned = value ?? false),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }

  Widget _appleChoice(
    String label,
    String selected,
    Map<String, String> options,
    ValueChanged<String> onChanged,
  ) {
    return CupertinoFormRow(
      prefix: Text(label),
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () async {
          final value = await showCupertinoModalPopup<String>(
            context: context,
            semanticsDismissible: true,
            builder: (context) => CupertinoActionSheet(
              title: Text(label),
              actions: [
                for (final option in options.entries)
                  CupertinoActionSheetAction(
                    isDefaultAction: option.key == selected,
                    onPressed: () => Navigator.pop(context, option.key),
                    child: Text(option.value),
                  ),
              ],
              cancelButton: CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
            ),
          );
          if (mounted && value != null) onChanged(value);
        },
        child: Text(options[selected] ?? selected, textAlign: TextAlign.end),
      ),
    );
  }
}

Widget _appleField(
  String label,
  TextEditingController controller, {
  bool secret = false,
  TextInputType? keyboard,
}) => CupertinoTextFormFieldRow(
  prefix: Text(label),
  controller: controller,
  obscureText: secret,
  autocorrect: false,
  enableSuggestions: !secret,
  keyboardType: keyboard,
  inputFormatters: keyboard == TextInputType.number
      ? [FilteringTextInputFormatter.digitsOnly]
      : null,
);

Widget _appleError(BuildContext context, String error) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
  child: Text(
    error,
    style: TextStyle(color: CupertinoColors.systemRed.resolveFrom(context)),
  ),
);

class _AppleForm extends StatelessWidget {
  const _AppleForm({
    required this.title,
    required this.submit,
    required this.onSubmit,
    required this.children,
  });

  final String title;
  final String submit;
  final VoidCallback onSubmit;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final desktop = Theme.of(context).platform == TargetPlatform.macOS;
    return SafeArea(
      top: desktop,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: LayoutBuilder(
          builder: (context, size) => Align(
            alignment: desktop ? Alignment.center : Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SizedBox(
                height: desktop
                    ? math.min(size.maxHeight * .9, 510)
                    : size.maxHeight * .9,
                child: CupertinoPopupSurface(
                  child: ColoredBox(
                    color: CupertinoColors.systemGroupedBackground.resolveFrom(
                      context,
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CupertinoButton(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              onPressed: () => Navigator.pop(context),
                              child: const Text('取消'),
                            ),
                            Expanded(
                              child: Text(
                                title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            CupertinoButton(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              onPressed: onSubmit,
                              child: Text(submit),
                            ),
                          ],
                        ),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.only(bottom: 12),
                            children: children,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

bool _isApple(BuildContext context) {
  final platform = Theme.of(context).platform;
  return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
}
