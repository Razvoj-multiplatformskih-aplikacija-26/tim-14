// SQLite radi samo na desktopu. U pregledaču se uzima druga verzija, pa se tamo lokalna baza ni ne kompajlira.
export 'server_dependencies_desktop.dart' if (dart.library.js_interop) 'server_dependencies_web.dart';
