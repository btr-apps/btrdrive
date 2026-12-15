#include <nautilus-extension.h>
#include <gio/gio.h>
#include <gmodule.h>
#include <stdbool.h>

#include "Selection.h"

extern bool btrdrive_menu_selection(BtrDriveMenuSelection items, bool activate, bool pin);

typedef struct { GObject parent; } BtrDriveMenu;
typedef struct { GObjectClass parent; } BtrDriveMenuClass;

static void menu_interface_init(NautilusMenuProviderInterface *iface);

G_DEFINE_DYNAMIC_TYPE_EXTENDED(BtrDriveMenu, btr_drive_menu, G_TYPE_OBJECT, 0,
	G_IMPLEMENT_INTERFACE_DYNAMIC(NAUTILUS_TYPE_MENU_PROVIDER, menu_interface_init))

static void btr_drive_menu_init(BtrDriveMenu *menu) { (void)menu; }
static void btr_drive_menu_class_init(BtrDriveMenuClass *klass) { (void)klass; }
static void btr_drive_menu_class_finalize(BtrDriveMenuClass *klass) { (void)klass; }

static bool selection(GPtrArray *paths, bool activate, bool pin) {
	static char program[] = BTRDRIVE_PROGRAM;
	struct BtrDriveSelection items = {
		program, (char **)paths->pdata, (int)paths->len
	};
	return btrdrive_menu_selection(&items, activate, pin);
}

// Keep the module and copied paths alive until activation has left GTK's thread.
static void run_action(GTask *task, gpointer provider, gpointer data, GCancellable *cancel) {
	(void)provider;
	(void)cancel;
	bool pin = g_object_get_data(G_OBJECT(task), "pin") != NULL;
	if (!selection(data, true, pin)) {
		g_warning("BTRDrive could not apply the folder action");
	}
	g_task_return_boolean(task, TRUE);
}

static void activate(NautilusMenuItem *item, GObject *provider) {
	GPtrArray *paths = g_object_get_data(G_OBJECT(item), "paths");
	GTask *task = g_task_new(provider, NULL, NULL, NULL);
	g_task_set_task_data(task, g_ptr_array_ref(paths), (GDestroyNotify)g_ptr_array_unref);
	g_object_set_data(G_OBJECT(task), "pin", g_object_get_data(G_OBJECT(item), "pin"));
	g_task_run_in_thread(task, run_action);
	g_object_unref(task);
}

static NautilusMenuItem *action(NautilusMenuProvider *provider, GPtrArray *paths, bool pin) {
	NautilusMenuItem *item = nautilus_menu_item_new(pin ? "BTRDrive::Pin" : "BTRDrive::Unpin",
		pin ? "Keep downloaded" : "Do not keep downloaded", NULL, pin ? "folder-download" : "folder");
	g_object_set_data_full(G_OBJECT(item), "paths", g_ptr_array_ref(paths), (GDestroyNotify)g_ptr_array_unref);
	g_object_set_data(G_OBJECT(item), "pin", GINT_TO_POINTER(pin));
	g_signal_connect_object(item, "activate", G_CALLBACK(activate), provider, 0);
	return item;
}

static GList *file_items(NautilusMenuProvider *provider, GList *files) {
	g_autoptr(GPtrArray) paths = g_ptr_array_new_with_free_func(g_free);
	for (GList *it = files; it; it = it->next) {
		NautilusFileInfo *file = it->data;
		g_autoptr(GFile) location = nautilus_file_info_get_location(file);
		gboolean folder = location && g_file_is_native(location) && !nautilus_file_info_is_gone(file)
			&& nautilus_file_info_get_file_type(file) == G_FILE_TYPE_DIRECTORY;
		g_ptr_array_add(paths, folder ? g_file_get_path(location) : NULL);
	}
	if (!selection(paths, false, false)) { return NULL; }
	GList *items = g_list_prepend(NULL, action(provider, paths, false));
	return g_list_prepend(items, action(provider, paths, true));
}

static void menu_interface_init(NautilusMenuProviderInterface *iface) { iface->get_file_items = file_items; }

G_MODULE_EXPORT void nautilus_module_initialize(GTypeModule *module) { btr_drive_menu_register_type(module); }
G_MODULE_EXPORT void nautilus_module_shutdown(void) {}
G_MODULE_EXPORT void nautilus_module_list_types(const GType **types, int *count) {
	static GType type;
	type = btr_drive_menu_get_type();
	*types = &type;
	*count = 1;
}
