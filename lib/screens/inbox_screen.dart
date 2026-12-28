import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../services/database_service.dart';
import 'hauler_directory_screen.dart';

class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  List<Map<String, dynamic>> _threads = [];
  bool _isLoading = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadThreads();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _loadThreadsSilent());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadThreads() async {
    try {
      final threads = await DatabaseService.instance.fetchChatThreads();
      if (!mounted) return;
      setState(() {
        _threads = threads;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading threads: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _loadThreadsSilent() async {
    try {
      final threads = await DatabaseService.instance.fetchChatThreads();
      if (!mounted) return;
      // Simple compare to check if contents or length changed
      bool hasChanged = threads.length != _threads.length;
      if (!hasChanged) {
        for (int i = 0; i < threads.length; i++) {
          if (threads[i]['lastMessage'] != _threads[i]['lastMessage'] ||
              threads[i]['time'] != _threads[i]['time']) {
            hasChanged = true;
            break;
          }
        }
      }
      if (hasChanged) {
        setState(() {
          _threads = threads;
        });
      }
    } catch (e) {
      debugPrint('Silent thread sync failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = theme.colorScheme.primary;
    final borderColor = isDark
        ? const Color(0xFF2B343B)
        : const Color(0xFFE8EDE0);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.colorScheme.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            PhosphorIconsRegular.caretLeft,
            color: theme.colorScheme.onSurface,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Inbox Messages',
          style: theme.textTheme.headlineMedium?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            fontFamily: 'Sora',
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _threads.isEmpty
              ? _buildEmptyState(isDark, theme)
              : RefreshIndicator(
                  onRefresh: _loadThreads,
                  color: primaryColor,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                    itemCount: _threads.length,
                    separatorBuilder: (context, index) => Divider(height: 24, color: borderColor),
                    itemBuilder: (context, index) {
                      final thread = _threads[index];
                      final isMe = thread['isMe'] as bool;
                      final partnerName = thread['partnerName'] as String;

                      return ListTile(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ChatScreen(
                                haulerName: partnerName,
                                haulerUserId: thread['partnerId'],
                              ),
                            ),
                          ).then((_) => _loadThreads());
                        },
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          width: 48,
                          height: 48,
                          decoration: const BoxDecoration(
                            color: Color(0xFF728A4E),
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: Text(
                              '👩',
                              style: TextStyle(fontSize: 24),
                            ),
                          ),
                        ),
                        title: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                partnerName,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'Sora',
                                ),
                              ),
                            ),
                            Text(
                              thread['time'] ?? '',
                              style: TextStyle(
                                fontFamily: 'DM Sans',
                                color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4.0),
                          child: Text(
                            isMe ? 'You: ${thread['lastMessage']}' : '${thread['lastMessage']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'DM Sans',
                              color: isDark ? const Color(0xFFB0C0A5) : Colors.grey.shade700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        trailing: Icon(
                          PhosphorIconsRegular.caretRight,
                          color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                          size: 16,
                        ),
                      );
                    },
                  ),
                ),
    );
  }

  Widget _buildEmptyState(bool isDark, ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF6FCF97).withValues(alpha: 0.1)
                    : const Color(0xFF4A6F28).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                PhosphorIconsRegular.chatsTeardrop,
                size: 48,
                color: isDark ? const Color(0xFF6FCF97) : const Color(0xFF4A6F28),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'No messages yet',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                fontFamily: 'Sora',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your conversations with haulers will appear here. Find a hauler and drop them a message to start.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'DM Sans',
                fontSize: 14,
                color: isDark ? const Color(0xFF8A9A86) : Colors.grey,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
