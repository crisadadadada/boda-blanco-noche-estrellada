import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'config.dart';

void main() => runApp(const BodaApp());

// ---------- Tema ----------
const navy = Color(0xFF1E2A5A);
const navyDark = Color(0xFF0B132B);
const gold = Color(0xFFD4AF6A);

class BodaApp extends StatelessWidget {
  const BodaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Boda A&J — Invitados',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: navy, primary: navy),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF6F4EE),
      ),
      home: const AuthGate(),
    );
  }
}

// ---------- API ----------
class Api {
  static String? jwt;
  static String? refreshToken;

  static Map<String, String> headers(String t) => {
        'apikey': supabaseAnonKey,
        'Authorization': 'Bearer $t',
        'Content-Type': 'application/json',
      };

  static Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('jwt', jwt ?? '');
    if (refreshToken != null) await p.setString('refresh', refreshToken!);
  }

  static Future<bool> _refresh() async {
    if (refreshToken == null) return false;
    try {
      final res = await http.post(
        Uri.parse('$supabaseUrl/auth/v1/token?grant_type=refresh_token'),
        headers: {'apikey': supabaseAnonKey, 'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': refreshToken}),
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body);
        jwt = d['access_token'] as String?;
        refreshToken = d['refresh_token'] as String?;
        await _persist();
        return jwt != null;
      }
    } catch (_) {}
    return false;
  }

  // Ejecuta un request; si el token expiró (401) lo renueva y reintenta una vez
  static Future<http.Response> _req(Future<http.Response> Function(String t) make) async {
    var res = await make(jwt ?? '');
    if (res.statusCode == 401 && await _refresh()) {
      res = await make(jwt ?? '');
    }
    return res;
  }

  static Future<bool> login(String email, String pass) async {
    try {
      final res = await http.post(
        Uri.parse('$supabaseUrl/auth/v1/token?grant_type=password'),
        headers: {'apikey': supabaseAnonKey, 'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'password': pass}),
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body);
        jwt = d['access_token'] as String?;
        refreshToken = d['refresh_token'] as String?;
        await _persist();
        return jwt != null;
      }
    } catch (_) {}
    return false;
  }

  static Future<http.Response> _authUser() => http.get(
        Uri.parse('$supabaseUrl/auth/v1/user'),
        headers: {'apikey': supabaseAnonKey, 'Authorization': 'Bearer ${jwt ?? ''}'},
      );

  static Future<bool> checkToken(String savedJwt, String? savedRefresh) async {
    jwt = savedJwt;
    refreshToken = savedRefresh;
    var res = await _authUser();
    if (res.statusCode == 401 && await _refresh()) {
      res = await _authUser();
    }
    return res.statusCode == 200;
  }

  static Future<void> clearSession() async {
    jwt = null;
    refreshToken = null;
    final p = await SharedPreferences.getInstance();
    await p.remove('jwt');
    await p.remove('refresh');
  }

  static Future<List<Guest>> list() async {
    final res = await _req((t) => http.get(
          Uri.parse('$supabaseUrl/rest/v1/invitados?select=*&order=nombre'),
          headers: headers(t),
        ));
    if (res.statusCode != 200) return [];
    return (jsonDecode(res.body) as List)
        .map((e) => Guest.fromJson(e))
        .toList();
  }

  static Future<void> insert(String nombre, int pases) async {
    final res = await _req((t) => http.post(
          Uri.parse('$supabaseUrl/rest/v1/invitados'),
          headers: headers(t),
          body: jsonEncode({
            'nombre': nombre,
            'pases': pases,
            'token': _genToken(),
          }),
        ));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Error ${res.statusCode}: ${res.body}');
    }
  }

  static Future<void> update(Guest g) async {
    final res = await _req((t) => http.patch(
          Uri.parse('$supabaseUrl/rest/v1/invitados?id=eq.${g.id}'),
          headers: headers(t),
          body: jsonEncode({
            'nombre': g.nombre,
            'pases': g.pases,
            'estado': g.estado,
            'asistentes': g.estado == 'no' ? 0 : g.asistentes,
          }),
        ));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Error ${res.statusCode}: ${res.body}');
    }
  }

  static Future<void> delete(String id) async {
    final res = await _req((t) => http.delete(
          Uri.parse('$supabaseUrl/rest/v1/invitados?id=eq.$id'),
          headers: headers(t),
        ));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Error ${res.statusCode}: ${res.body}');
    }
  }

  static String _genToken() {
    const chars = 'abcdefghjkmnpqrstuvwxyz23456789';
    final r = Random.secure();
    return List.generate(6, (_) => chars[r.nextInt(chars.length)]).join();
  }
}

// ---------- Modelo ----------
class Guest {
  final String id;
  String nombre;
  int pases;
  final String token;
  final String? respondidoAt;
  String estado;
  int asistentes;

  Guest({
    required this.id,
    required this.nombre,
    required this.pases,
    required this.token,
    required this.estado,
    required this.asistentes,
    this.respondidoAt,
  });

  factory Guest.fromJson(Map<String, dynamic> j) => Guest(
        id: j['id'],
        nombre: j['nombre'],
        pases: j['pases'],
        token: j['token'],
        estado: j['estado'] ?? 'pendiente',
        asistentes: j['asistentes'] ?? 0,
        respondidoAt: j['respondido_at'],
      );

  String get link => '$siteUrl?i=$token';

  String? get respondioLabel {
    final iso = respondidoAt;
    if (iso == null) return null;
    try {
      final d = DateTime.parse(iso).toLocal();
      const meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
      final h = d.hour.toString().padLeft(2, '0');
      final m = d.minute.toString().padLeft(2, '0');
      return '${d.day} ${meses[d.month - 1]} ${d.year}, $h:$m';
    } catch (_) {
      return null;
    }
  }

  String get estadoLabel => switch (estado) {
        'confirmado' => 'Confirmado',
        'no' => 'No asistirá',
        _ => 'Pendiente',
      };
}

// ---------- Auth ----------
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  String? _jwt;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('jwt');
      final refresh = prefs.getString('refresh');
      if (saved != null && await Api.checkToken(saved, refresh)) {
        setState(() { _jwt = Api.jwt; _loading = false; });
        return;
      }
    } catch (_) {}
    setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_jwt == null) {
      return LoginScreen(onLogin: () {
        setState(() => _jwt = Api.jwt);
      });
    }
    return HomeScreen(
      onLogout: () async {
        await Api.clearSession();
        setState(() => _jwt = null);
      },
    );
  }
}

class LoginScreen extends StatefulWidget {
  final VoidCallback onLogin;
  const LoginScreen({super.key, required this.onLogin});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String _error = '';

  Future<void> _login() async {
    setState(() { _busy = true; _error = ''; });
    try {
      final ok = await Api.login(_email.text.trim(), _pass.text);
      if (ok) {
        widget.onLogin();
        return;
      }
      setState(() { _busy = false; _error = 'Credenciales incorrectas'; });
    } catch (_) {
      setState(() { _busy = false; _error = 'Error de conexión, intenta de nuevo'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F4EE),
      body: Center(
        child: Card(
          margin: const EdgeInsets.all(24),
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Boda Alexandra & José',
                    style: TextStyle(fontSize: 22, color: navy, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                const Text('Panel de invitados', style: TextStyle(color: Colors.grey)),
                const SizedBox(height: 24),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pass,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: 'Contraseña',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  onSubmitted: (_) => _login(),
                ),
                const SizedBox(height: 8),
                Text(_error, style: const TextStyle(color: Colors.red)),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : _login,
                    child: _busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Ingresar'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------- Panel ----------
class HomeScreen extends StatefulWidget {
  final VoidCallback onLogout;
  const HomeScreen({super.key, required this.onLogout});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Guest>? _guests;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await Api.list().timeout(const Duration(seconds: 15));
      setState(() {
        _guests = list;
        _error = list.isEmpty ? 'No se pudieron cargar los invitados' : '';
      });
    } catch (_) {
      setState(() {
        _guests = _guests ?? const <Guest>[];
        _error = 'Error de conexión';
      });
    }
  }

  List<Guest> get _list => _guests ?? const <Guest>[];

  int get _confirmados => _list.where((g) => g.estado == 'confirmado').length;
  int get _pendientes => _list.where((g) => g.estado == 'pendiente').length;
  int get _no => _list.where((g) => g.estado == 'no').length;
  int get _asistentes => _list.where((g) => g.estado == 'confirmado').fold(0, (s, g) => s + g.asistentes);
  int get _pasesTotal => _list.fold(0, (s, g) => s + g.pases);

  void _showError(Object e) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Error: $e'), duration: const Duration(seconds: 4)),
    );
  }

  Future<void> _addGuest() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _GuestFormDialog(),
    );
    if (result != null) {
      try {
        await Api.insert(result['nombre'], result['pases']);
        _load();
      } catch (e) {
        _showError(e);
      }
    }
  }

  Future<void> _editGuest(Guest g) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => _GuestEditDialog(guest: g),
    );
    if (result == true) {
      try {
        await Api.update(g);
        _load();
      } catch (e) {
        _showError(e);
      }
    }
  }

  void _copyLink(Guest g) {
    Clipboard.setData(ClipboardData(text: g.link));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Link copiado: ${g.nombre}'), duration: const Duration(seconds: 2)),
    );
  }

  void _shareGuest(Guest g) {
    SharePlus.instance.share(ShareParams(
      text: 'Hola ${g.nombre}, aquí está tu invitación a nuestra boda:\n${g.link}',
      subject: 'Invitación boda Alexandra & José',
    ));
  }

  Future<void> _export() async {
    final confirmados = _list.where((g) => g.estado == 'confirmado').toList();
    if (confirmados.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay invitados confirmados aún')),
      );
      return;
    }
    var csv = '﻿Nombre;Asistentes;Pases\n';
    var total = 0;
    for (final g in confirmados) {
      total += g.asistentes;
      csv += '"${g.nombre.replaceAll('"', '""')}";${g.asistentes};${g.pases}\n';
    }
    csv += '"TOTAL";$total;\n';
    await SharePlus.instance.share(ShareParams(
      files: [
        XFile.fromData(
          utf8.encode(csv),
          mimeType: 'text/csv',
          name: 'confirmados-boda.csv',
        ),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFFF6F4EE),
        foregroundColor: navy,
        elevation: 0,
        centerTitle: true,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Text('Panel de Invitados',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: navy)),
            Text('Alexandra & José — 26 de diciembre de 2026',
                style: TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.ios_share, color: navy), onPressed: _export, tooltip: 'Exportar confirmados'),
          IconButton(icon: const Icon(Icons.logout, color: navy), onPressed: widget.onLogout),
        ],
      ),
      body: _guests == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _StatsCard(
                    total: _guests!.length,
                    confirmados: _confirmados,
                    pendientes: _pendientes,
                    no: _no,
                    asistentes: _asistentes,
                    pasesTotal: _pasesTotal,
                  ),
                  if (_error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(_error, style: const TextStyle(color: Colors.red)),
                    ),
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: gold.withOpacity(0.4)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Row(
                        children: [
                          const Text('Invitados',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: navy)),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: _addGuest,
                            icon: const Icon(Icons.person_add, size: 18),
                            label: const Text('Agregar nuevo invitado'),
                            style: FilledButton.styleFrom(
                              backgroundColor: gold,
                              foregroundColor: navyDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ..._guests!.map((g) => _GuestTile(
                        guest: g,
                        onTap: () => _editGuest(g),
                        onCopy: () => _copyLink(g),
                        onShare: () => _shareGuest(g),
                      )),
                ],
              ),
            ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  final int total, confirmados, pendientes, no, asistentes, pasesTotal;
  const _StatsCard({
    required this.total,
    required this.confirmados,
    required this.pendientes,
    required this.no,
    required this.asistentes,
    required this.pasesTotal,
  });

  @override
  Widget build(BuildContext context) {
    Widget stat(String label, String value, Color color) => Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: gold.withOpacity(0.5)),
            ),
            child: Column(
              children: [
                Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
                Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
              ],
            ),
          ),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(children: [
              stat('Total', '$total', navy),
              stat('Conf.', '$confirmados', Colors.green),
              stat('Pend.', '$pendientes', Colors.orange),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              stat('No asisten', '$no', Colors.red),
              stat('Asistentes', '$asistentes', navy),
              stat('Pases', '$pasesTotal', gold),
            ]),
          ],
        ),
      ),
    );
  }
}

class _GuestTile extends StatelessWidget {
  final Guest guest;
  final VoidCallback onTap;
  final VoidCallback onCopy;
  final VoidCallback onShare;
  const _GuestTile({required this.guest, required this.onTap, required this.onCopy, required this.onShare});

  Color get _estadoColor => switch (guest.estado) {
        'confirmado' => Colors.green,
        'no' => Colors.red,
        _ => Colors.orange,
      };

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: gold.withOpacity(0.4)),
      ),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: _estadoColor.withOpacity(0.15),
          child: Text(
            guest.nombre.isNotEmpty ? guest.nombre[0].toUpperCase() : '?',
            style: TextStyle(color: _estadoColor, fontWeight: FontWeight.bold),
          ),
        ),
        title: Text(guest.nombre, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${guest.pases} pase${guest.pases > 1 ? 's' : ''} · ${guest.asistentes} asistirá${guest.asistentes == 1 ? '' : 'n'}'),
            if (guest.respondioLabel != null)
              Text('Respondió: ${guest.respondioLabel}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Chip(
              label: Text(guest.estadoLabel, style: const TextStyle(fontSize: 11, color: Colors.white)),
              backgroundColor: _estadoColor,
              visualDensity: VisualDensity.compact,
            ),
            IconButton(icon: const Icon(Icons.copy, size: 20), onPressed: onCopy, tooltip: 'Copiar link'),
            IconButton(icon: const Icon(Icons.share, size: 20), onPressed: onShare, tooltip: 'Enviar por WhatsApp'),
          ],
        ),
      ),
    );
  }
}

// ---------- Dialogs ----------
class _GuestFormDialog extends StatefulWidget {
  const _GuestFormDialog();
  @override
  State<_GuestFormDialog> createState() => _GuestFormDialogState();
}

class _GuestFormDialogState extends State<_GuestFormDialog> {
  final _name = TextEditingController();
  int _pases = 2;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nuevo invitado'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nombre', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _pases,
            decoration: const InputDecoration(labelText: 'Pases', border: OutlineInputBorder()),
            items: [1, 2, 3, 4].map((p) => DropdownMenuItem(value: p, child: Text('$p pase${p > 1 ? 's' : ''}'))).toList(),
            onChanged: (v) => setState(() => _pases = v ?? 2),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            if (_name.text.trim().isEmpty) return;
            Navigator.pop(context, {'nombre': _name.text.trim(), 'pases': _pases});
          },
          child: const Text('Agregar'),
        ),
      ],
    );
  }
}

class _GuestEditDialog extends StatefulWidget {
  final Guest guest;
  const _GuestEditDialog({required this.guest});
  @override
  State<_GuestEditDialog> createState() => _GuestEditDialogState();
}

class _GuestEditDialogState extends State<_GuestEditDialog> {
  late final TextEditingController _nombre =
      TextEditingController(text: widget.guest.nombre);
  late String _estado = widget.guest.estado;
  late int _pases = widget.guest.pases;
  late int _asistentes = widget.guest.asistentes;

  @override
  Widget build(BuildContext context) {
    final g = widget.guest;
    return AlertDialog(
      title: const Text('Editar invitado'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Link: ${g.link}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 16),
            TextField(
              controller: _nombre,
              decoration: const InputDecoration(labelText: 'Nombre', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _pases,
              decoration: const InputDecoration(labelText: 'Pases disponibles', border: OutlineInputBorder()),
              items: [1, 2, 3, 4]
                  .map((p) => DropdownMenuItem(value: p, child: Text('$p pase${p > 1 ? 's' : ''}')))
                  .toList(),
              onChanged: (v) => setState(() {
                _pases = v ?? 1;
                if (_asistentes > _pases) _asistentes = _pases;
              }),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _estado,
              decoration: const InputDecoration(labelText: 'Estado', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'pendiente', child: Text('Pendiente')),
                DropdownMenuItem(value: 'confirmado', child: Text('Confirmado')),
                DropdownMenuItem(value: 'no', child: Text('No asistirá')),
              ],
              onChanged: (v) => setState(() => _estado = v ?? 'pendiente'),
            ),
            if (_estado == 'confirmado') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _asistentes.clamp(1, _pases),
                decoration: InputDecoration(labelText: 'Asistentes (máx $_pases)', border: const OutlineInputBorder()),
                items: List.generate(_pases, (i) => i + 1)
                    .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                    .toList(),
                onChanged: (v) => setState(() => _asistentes = v ?? 1),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            try {
              await Api.delete(g.id);
              if (context.mounted) Navigator.pop(context, true);
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Error al eliminar: $e'), duration: const Duration(seconds: 4)),
                );
              }
            }
          },
          child: const Text('Eliminar', style: TextStyle(color: Colors.red)),
        ),
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            final nombre = _nombre.text.trim();
            if (nombre.isNotEmpty) g.nombre = nombre;
            g.pases = _pases;
            g.estado = _estado;
            g.asistentes = _estado == 'no' ? 0 : _asistentes.clamp(1, _pases);
            Navigator.pop(context, true);
          },
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
