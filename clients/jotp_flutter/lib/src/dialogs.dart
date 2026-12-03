// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'otp.dart';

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

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Cloudflare 同步'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
}
