/// §DATA.CATEGORY_EDIT_HOOK — 0.2.3 W3. Manage categories calls [CategoryEditHook.changed] right after a
/// category was added, renamed, deleted or restored.
///
/// The auto-read build sets [hook] to the waiting repository's ONE category-names refresh
/// (`RealWaitingRepository.refreshCategoryNames`, real_waiting_auto.dart): it rewrites the names the phone alert
/// and the background parse read (prefs `autoread_cat_names_v1`), only when they changed. Before W3 those names
/// were refreshed only at the end of an app import, so after an edit a deleted category could still show as the
/// alert's button or a new one was missing. The standard build has no hook: nothing happens.
class CategoryEditHook {
  CategoryEditHook._();

  /// The refresh to run after an edit. Null in a build with no auto-read.
  static Future<void> Function()? hook;

  /// Runs [hook]. Never throws: the edit itself is already saved, a failed refresh is tried again at the next
  /// edit or app import.
  static Future<void> changed() async {
    final h = hook;
    if (h == null) return;
    try {
      await h();
    } catch (_) {}
  }
}
