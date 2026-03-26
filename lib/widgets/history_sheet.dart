import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/player_data.dart';
import '../services/storage_service.dart';

class HistorySheet extends StatefulWidget {
  final StorageService storageService;
  final Function(PlayerData) onLoad;

  const HistorySheet(
      {super.key, required this.storageService, required this.onLoad});

  @override
  State<HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends State<HistorySheet> {
  List<PlayerData> _history = [];
  List<PlayerData> _saved = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final history = await widget.storageService.getHistory();
    // Sort history by date descending (newest first), if not already
    history.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    final saved = await widget.storageService.getSaved();
    // Sort saved by date descending?
    saved.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    if (mounted) {
      setState(() {
        _history = history;
        _saved = saved;
        _isLoading = false;
      });
    }
  }

  Future<void> _deleteItem(PlayerData data, bool isSavedList) async {
    if (isSavedList) {
      await widget.storageService.deleteFromSaved(data);
      setState(() {
        _saved.removeWhere((p) => p.timestamp.isAtSameMomentAs(data.timestamp));
      });
    } else {
      await widget.storageService.deleteFromHistory(data);
      setState(() {
        _history
            .removeWhere((p) => p.timestamp.isAtSameMomentAs(data.timestamp));
      });
    }
  }

  Future<void> _saveToFavorites(PlayerData data) async {
    // Check if already saved?
    final alreadySaved =
        _saved.any((s) => s.timestamp.isAtSameMomentAs(data.timestamp));
    if (alreadySaved) return;

    await widget.storageService.saveToFavorites(data);
    setState(() {
      _saved.insert(0, data);
    });

    // Optional: Show SnackBar? It might be behind the modal.
    // Better to rely on the icon changing to valid feedback.
  }

  bool _isItemSaved(PlayerData data) {
    return _saved.any((s) => s.timestamp.isAtSameMomentAs(data.timestamp));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(
            tabs: [Tab(text: "Geçmiş"), Tab(text: "Kaydedilenler")],
            indicatorColor: Color(0xFF00E5FF),
            labelColor: Colors.white,
            unselectedLabelColor: Colors.grey,
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    children: [
                      _buildList(_history, false),
                      _buildList(_saved, true),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildList(List<PlayerData> items, bool isSavedList) {
    if (items.isEmpty) {
      return const Center(
          child:
              Text("Kayıt bulunamadı", style: TextStyle(color: Colors.grey)));
    }

    return ListView.separated(
      itemCount: items.length,
      separatorBuilder: (context, index) =>
          const Divider(color: Colors.white10),
      itemBuilder: (context, index) {
        final data = items[index];
        final dateStr = DateFormat('dd.MM.yyyy HH:mm').format(data.timestamp);

        // Determine if this specific item is in the saved list (for History tab)
        final isAlreadySaved = isSavedList ? true : _isItemSaved(data);

        return ListTile(
          leading: Icon(isSavedList ? Icons.favorite : Icons.history,
              color: isSavedList ? Colors.redAccent : Colors.grey),
          title: Text(data.name, // Use displayName if available
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: Text(dateStr,
              style: const TextStyle(color: Colors.grey, fontSize: 12)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // If in History tab, show Save button logic
              if (!isSavedList)
                IconButton(
                  icon: Icon(
                      isAlreadySaved ? Icons.favorite : Icons.favorite_border,
                      color: isAlreadySaved ? Colors.redAccent : Colors.grey,
                      size: 20),
                  onPressed: isAlreadySaved
                      // If already saved, maybe pressing it removes it? Or does nothing?
                      // User request implies they want successful save feedback.
                      // If already saved, let's just do nothing or maybe show a toast?
                      // Let's disable the action effectively if it's already saved,
                      // or toggling it (remove) matches main screen behavior.
                      // Implementation: If saved, do nothing (read-only indicator) to avoid accidental delete from history view.
                      ? null
                      : () => _saveToFavorites(data),
                  tooltip: isAlreadySaved ? 'Zaten Kayıtlı' : 'Favorilere Ekle',
                ),
              IconButton(
                icon: const Icon(Icons.delete, color: Colors.grey, size: 20),
                onPressed: () => _deleteItem(data, isSavedList),
                tooltip: 'Sil',
              ),
            ],
          ),
          onTap: () {
            widget.onLoad(data);
            Navigator.pop(context);
          },
        );
      },
    );
  }
}
