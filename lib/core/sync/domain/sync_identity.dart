class SyncIdentity {
  const SyncIdentity(
    this.currentUserId, {
    bool canSyncRemotely = false,
  }) : _canSyncRemotely = canSyncRemotely;

  final String? currentUserId;
  final bool _canSyncRemotely;

  bool get isAuthenticated => currentUserId?.trim().isNotEmpty == true;
  bool get canSyncRemotely => isAuthenticated && _canSyncRemotely;
}
