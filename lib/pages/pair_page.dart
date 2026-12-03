import 'package:material_ui/material_ui.dart';
import '../api/http_client.dart';
import '../config/app_config.dart';
import '../services/lingxi_services.dart';
import '../theme/lx_theme.dart';
import 'sessions_page.dart';

/// 设备配对页：输入桌面端地址（局域网或 Tailscale IP）与 6 位一次性配对码兑换 Bearer 凭证。
class PairPage extends StatefulWidget {
  const PairPage({
    super.key,
    required this.services,
    this.expired = false,
  });

  final LingXiServices services;
  final bool expired;

  @override
  State<PairPage> createState() => _PairPageState();
}

class _PairPageState extends State<PairPage> {
  late final TextEditingController _baseUrlController;
  late final TextEditingController _codeController;
  late final TextEditingController _deviceController;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final remembered = widget.services.configStore.endpoint;
    _baseUrlController = TextEditingController(
      text: remembered?.baseUrl ?? 'http://100.66.168.1:8088',
    );
    _codeController = TextEditingController();
    _deviceController = TextEditingController(
      text: (remembered?.deviceName.isNotEmpty ?? false)
          ? remembered!.deviceName
          : '我的手机',
    );
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _codeController.dispose();
    _deviceController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final url = normalizeBaseUrl(_baseUrlController.text);
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(url)) {
      _showToast('地址需以 http:// 或 https:// 开头');
      return;
    }
    final code = _codeController.text.trim();
    if (code.length != 6) {
      _showToast('配对码为 6 位数字');
      return;
    }

    setState(() => _submitting = true);
    try {
      final result = await widget.services.remoteApi.exchange(
        baseUrl: url,
        code: code,
        deviceName: _deviceController.text,
      );
      await widget.services.configStore.saveConfig(
        PairConfig(
          baseUrl: url,
          token: result.token,
          deviceId: result.deviceId,
          deviceName: result.name,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => SessionsPage(services: widget.services)),
        (_) => false,
      );
    } catch (error) {
      if (mounted) _showToast(describeError(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showToast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return Scaffold(
      appBar: AppBar(
        title: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text('配对电脑端', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: colors.borderSubtle),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.expired) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.warningSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.warning.withValues(alpha: 0.5)),
                ),
                child: Text(
                  '电脑端密钥已变更或设备被移除，之前的配对已失效。地址已帮你填好，重新输入配对码即可。',
                  style: TextStyle(fontSize: 13, height: 1.5, color: colors.warning),
                ),
              ),
              const SizedBox(height: 14),
            ],
            Text(
              '在电脑端「设置 → 远程接入」生成一次性配对码，填到下面。手机与电脑需在同一局域网或 Tailscale 网络下。',
              style: TextStyle(fontSize: 13, height: 1.55, color: colors.textMuted),
            ),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Column(
                children: [
                  _FormRow(
                    label: '电脑地址',
                    controller: _baseUrlController,
                    hint: 'http://100.x.x.x:8088',
                    keyboardType: TextInputType.url,
                  ),
                  Divider(height: 1, color: colors.borderSubtle),
                  _FormRow(
                    label: '配对码',
                    controller: _codeController,
                    hint: '6 位数字',
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                  ),
                  Divider(height: 1, color: colors.borderSubtle),
                  _FormRow(
                    label: '设备名',
                    controller: _deviceController,
                    hint: '我的手机',
                    maxLength: 20,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              height: 46,
              child: FilledButton(
                onPressed: _submitting ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accent,
                  foregroundColor: colors.textOnAccent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  _submitting ? '配对中…' : '配对',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FormRow extends StatelessWidget {
  const _FormRow({
    required this.label,
    required this.controller,
    required this.hint,
    this.keyboardType,
    this.maxLength,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final TextInputType? keyboardType;
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: colors.textPrimary),
            ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: keyboardType,
              maxLength: maxLength,
              style: TextStyle(fontSize: 14, color: colors.textPrimary),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(fontSize: 14, color: colors.fieldPlaceholder),
                counterText: '',
                border: InputBorder.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
