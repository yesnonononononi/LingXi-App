import 'package:material_ui/material_ui.dart';
import '../api/http_client.dart';
import '../api/session_api.dart';
import '../services/lingxi_services.dart';
import '../theme/lx_theme.dart';
import 'chat_page.dart';
import 'pair_page.dart';

/// 会话列表页：搜索、置顶优先排序、长按置顶/删除、新建会话、明暗主题切换与解除配对。
class SessionsPage extends StatefulWidget {
  const SessionsPage({super.key, required this.services});

  final LingXiServices services;

  @override
  State<SessionsPage> createState() => _SessionsPageState();
}

class _SessionsPageState extends State<SessionsPage> {
  final TextEditingController _searchController = TextEditingController();
  List<SessionVO> _sessions = const [];
  bool _loading = false;
  bool _creating = false;
  String _keyword = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<SessionVO> get _visibleSessions {
    final key = _keyword.trim().toLowerCase();
    final filtered = key.isEmpty
        ? _sessions
        : _sessions.where((s) => (s.name ?? '').toLowerCase().contains(key)).toList();
    final copy = [...filtered];
    copy.sort((a, b) => (b.isPinned ? 1 : 0) - (a.isPinned ? 1 : 0));
    return copy;
  }

  Future<void> _load() async {
    if (widget.services.configStore.config == null) {
      _goPair();
      return;
    }
    setState(() => _loading = true);
    try {
      final page = await widget.services.sessionApi.listSessions();
      if (!mounted) return;
      setState(() => _sessions = page.records);
    } catch (error) {
      if (!mounted) return;
      _showToast(describeError(error));
      if (error is ApiError && error.kind == ApiErrorKind.unauthorized) {
        _goPair(expired: true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createSession() async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      final session = await widget.services.sessionApi.createSession();
      await _load();
      if (mounted) _openSession(session);
    } catch (error) {
      if (mounted) _showToast(describeError(error));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  void _openSession(SessionVO session) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => ChatPage(services: widget.services, sessionId: session.id),
          ),
        )
        .then((_) => _load());
  }

  void _showActions(SessionVO session) {
    final colors = context.lx;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                session.isPinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                color: colors.textSecondary,
              ),
              title: Text(
                session.isPinned ? '取消置顶' : '置顶会话',
                style: TextStyle(color: colors.textPrimary),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _togglePin(session);
              },
            ),
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: colors.danger),
              title: Text('删除会话', style: TextStyle(color: colors.danger)),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDelete(session);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _togglePin(SessionVO session) async {
    try {
      final updated = await widget.services.sessionApi.setSessionPinned(
        session.id,
        !session.isPinned,
      );
      if (!mounted) return;
      setState(() {
        _sessions = [
          for (final item in _sessions)
            if (item.id == session.id)
              item.copyWith(isPinned: updated.isPinned, name: updated.name)
            else
              item,
        ];
      });
    } catch (error) {
      if (mounted) _showToast(describeError(error));
    }
  }

  void _confirmDelete(SessionVO session) {
    final colors = context.lx;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除会话', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        content: Text(
          '删除「${session.name?.isNotEmpty == true ? session.name : '未命名会话'}」？该操作不可撤销。',
          style: TextStyle(fontSize: 14, color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('取消', style: TextStyle(color: colors.textMuted)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _deleteSession(session);
            },
            child: Text('删除', style: TextStyle(color: colors.danger)),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteSession(SessionVO session) async {
    try {
      await widget.services.sessionApi.deleteSession(session.id);
      if (!mounted) return;
      setState(() {
        _sessions = _sessions.where((s) => s.id != session.id).toList();
      });
      _showToast('已删除');
    } catch (error) {
      if (mounted) _showToast(describeError(error));
    }
  }

  void _confirmUnpair() {
    final colors = context.lx;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('解除配对', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        content: Text(
          '清除本机凭证并重新配对？',
          style: TextStyle(fontSize: 14, color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('取消', style: TextStyle(color: colors.textMuted)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await widget.services.configStore.clearConfig();
              if (mounted) _goPair();
            },
            child: Text('确定', style: TextStyle(color: colors.danger)),
          ),
        ],
      ),
    );
  }

  void _toggleTheme() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    widget.services.configStore.setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  void _goPair({bool expired = false}) {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => PairPage(services: widget.services, expired: expired),
      ),
      (_) => false,
    );
  }

  void _showToast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _formatTime(Object? raw) {
    if (raw == null) return '';
    DateTime? dt;
    if (raw is num) {
      dt = DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    } else {
      dt = DateTime.tryParse(raw.toString())?.toLocal();
    }
    if (dt == null) return '';
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }
    return '${dt.month}/${dt.day} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final visible = _visibleSessions;

    return Scaffold(
      appBar: AppBar(
        title: const Padding(
          padding: EdgeInsets.only(left: 16),
          child: Text('LingXi', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        ),
        actions: [
          IconButton(
            tooltip: '切换主题',
            onPressed: _toggleTheme,
            icon: Icon(
              colors.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              size: 20,
              color: colors.textSecondary,
            ),
          ),
          IconButton(
            tooltip: '解除配对',
            onPressed: _confirmUnpair,
            icon: Icon(Icons.link_off_rounded, size: 20, color: colors.textSecondary),
          ),
          const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: colors.borderSubtle),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: colors.fieldBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, size: 18, color: colors.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: (v) => setState(() => _keyword = v),
                      style: TextStyle(fontSize: 14, color: colors.textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '搜索会话名',
                        hintStyle: TextStyle(fontSize: 14, color: colors.fieldPlaceholder),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                  if (_keyword.isNotEmpty)
                    GestureDetector(
                      onTap: () {
                        _searchController.clear();
                        setState(() => _keyword = '');
                      },
                      child: Icon(Icons.close_rounded, size: 16, color: colors.textMuted),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              color: colors.accent,
              onRefresh: _load,
              child: _loading && _sessions.isEmpty
                  ? Center(
                      child: CircularProgressIndicator(strokeWidth: 2, color: colors.accent),
                    )
                  : visible.isEmpty
                      ? ListView(
                          children: [
                            SizedBox(height: MediaQuery.sizeOf(context).height * 0.25),
                            Center(
                              child: Text(
                                _keyword.isNotEmpty ? '没有匹配的会话' : '还没有会话，点击右下角新建',
                                style: TextStyle(fontSize: 14, color: colors.textMuted),
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 88),
                          itemCount: visible.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (_, index) {
                            final session = visible[index];
                            final running = session.runStatus == 'RUNNING';
                            final suspended = session.runStatus == 'SUSPENDED';

                            return Material(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _openSession(session),
                                onLongPress: () => _showActions(session),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: colors.borderSubtle),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                if (session.isPinned) ...[
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 1,
                                                    ),
                                                    margin: const EdgeInsets.only(right: 6),
                                                    decoration: BoxDecoration(
                                                      color: colors.accentSoft,
                                                      borderRadius: BorderRadius.circular(5),
                                                    ),
                                                    child: Text(
                                                      '置顶',
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontWeight: FontWeight.w500,
                                                        color: colors.textSecondary,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                                Expanded(
                                                  child: Text(
                                                    session.name?.isNotEmpty == true
                                                        ? session.name!
                                                        : '未命名会话',
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 14.5,
                                                      fontWeight: FontWeight.w500,
                                                      color: colors.textPrimary,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              _formatTime(session.updateTime ?? session.createTime),
                                              style: TextStyle(fontSize: 12, color: colors.textFaint),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (running || suspended)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: running ? colors.accentSoft : colors.warningSoft,
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            running ? '执行中' : '已挂起',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w500,
                                              color: running ? colors.textPrimary : colors.warning,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _creating ? null : _createSession,
        backgroundColor: colors.accent,
        foregroundColor: colors.textOnAccent,
        icon: _creating
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: colors.textOnAccent),
              )
            : const Icon(Icons.add_rounded, size: 20),
        label: const Text('新建对话', style: TextStyle(fontWeight: FontWeight.w600)),
      ),
    );
  }
}
