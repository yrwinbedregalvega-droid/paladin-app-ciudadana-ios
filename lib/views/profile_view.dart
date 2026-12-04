import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/providers.dart';
import '../providers/api_providers.dart';
import '../widgets/server_link_dialog.dart';

class ProfileView extends ConsumerStatefulWidget {
  const ProfileView({super.key});

  @override
  ConsumerState<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends ConsumerState<ProfileView> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();

  void _showAddContactDialog() {
    _nameController.clear();
    _phoneController.clear();
    final primaryColor = ref.read(brandConfigProvider).effectivePrimaryColor;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Nuevo Contacto de Emergencia', style: TextStyle(fontWeight: FontWeight.bold, color: primaryColor)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Nombre del contacto (ej. Mamá, Hermano)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Número de Teléfono'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () async {
              final name = _nameController.text.trim();
              final phone = _phoneController.text.trim();
              if (name.isNotEmpty && phone.isNotEmpty) {
                await ref.read(profileProvider.notifier).addContact(name, phone);
                if (mounted) Navigator.pop(ctx);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: ref.read(brandConfigProvider).buttonColor,
              foregroundColor: Colors.white,
            ),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteContact(int index) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar Contacto'),
        content: const Text('¿Estás seguro de que deseas eliminar este contacto de emergencia?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () async {
              await ref.read(profileProvider.notifier).deleteContact(index);
              if (mounted) Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(profileProvider);
    final brandConfig = ref.watch(brandConfigProvider);
    final primaryColor = brandConfig.effectivePrimaryColor;
    final secondaryColor = brandConfig.effectiveSecondaryColor;
    final myReportsAsync = ref.watch(myReportsProvider(profileState.profile.userId));

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
        boxShadow: [
          BoxShadow(
            color: Colors.black45,
            blurRadius: 15,
            offset: Offset(0, -5),
          )
        ],
      ),
      child: SafeArea(
        child: DefaultTabController(
          length: 3,
          child: Column(
            children: [
            Container(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              decoration: BoxDecoration(
                color: primaryColor,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                border: const Border(bottom: BorderSide(color: Colors.white12, width: 1)),
              ),
              child: Column(
                children: [
                  // Sharp tactical handle
                  Container(
                    width: 48,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.white54,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const Text(
                    'MI PERFIL',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TabBar(
                    labelColor: Colors.white,
                    unselectedLabelColor: Colors.white54,
                    indicatorColor: secondaryColor,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    tabs: const [
                      Tab(text: 'Datos Personales'),
                      Tab(
                        child: Text(
                          'Contactos de\nConfianza',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      Tab(text: 'Mis Reportes'),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  // Tab 1: Mis Datos Personales
                  const PersonalDataTab(),

                  // Tab 2: Emergency Contacts
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: profileState.contacts.isEmpty
                              ? const Center(
                                  child: Text(
                                    'No has agregado contactos de emergencia aún.',
                                    style: TextStyle(color: Colors.blueGrey),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: profileState.contacts.length,
                                  separatorBuilder: (_, __) => const Divider(),
                                  itemBuilder: (context, index) {
                                    final contact = profileState.contacts[index];
                                    return ListTile(
                                      title: Text(contact.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                      subtitle: Text(contact.phone),
                                      leading: CircleAvatar(
                                        backgroundColor: primaryColor,
                                        child: const Icon(Icons.person, color: Colors.white),
                                      ),
                                      trailing: IconButton(
                                        icon: const Icon(Icons.delete_outline, color: Colors.red),
                                        onPressed: () => _confirmDeleteContact(index),
                                      ),
                                    );
                                  },
                                ),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: _showAddContactDialog,
                          icon: const Icon(Icons.add),
                          label: const Text('Añadir Contacto de Confianza'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: brandConfig.buttonColor,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Tab 3: My Reports
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: myReportsAsync.when(
                      data: (reports) {
                        if (reports.isEmpty) {
                          return const Center(
                            child: Text(
                              'Aún no has enviado reportes desde este dispositivo.',
                              style: TextStyle(color: Colors.blueGrey),
                            ),
                          );
                        }
                        return ListView.builder(
                          itemCount: reports.length,
                          itemBuilder: (context, index) {
                            final r = reports[index];
                            final isResolved = r.status == 'resolved';
                            return Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              elevation: 2,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              child: ListTile(
                                leading: Icon(
                                  isResolved ? Icons.check_circle : Icons.hourglass_bottom,
                                  color: isResolved ? Colors.green : Colors.amber.shade700,
                                  size: 32,
                                ),
                                title: Text(r.type, style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text(
                                  '${r.details}\nEstado: ${isResolved ? "Resuelto" : "En Revisión"}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: isResolved ? Colors.green.shade100 : Colors.amber.shade100,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    isResolved ? 'Resuelto' : 'En proceso',
                                    style: TextStyle(
                                      color: isResolved ? Colors.green.shade800 : Colors.amber.shade900,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                      loading: () => Center(child: CircularProgressIndicator(color: primaryColor)),
                      error: (err, _) => Center(child: Text('Error: $err', style: const TextStyle(color: Colors.red))),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class PersonalDataTab extends ConsumerStatefulWidget {
  const PersonalDataTab({super.key});

  @override
  ConsumerState<PersonalDataTab> createState() => _PersonalDataTabState();
}

class _PersonalDataTabState extends ConsumerState<PersonalDataTab> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  bool _initialized = false;
  bool _isEditing = false;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(profileProvider);
    final brandConfig = ref.watch(brandConfigProvider);
    final primaryColor = brandConfig.effectivePrimaryColor;

    final hasSavedData = profileState.profile.name.isNotEmpty;
    final bool canEdit = !hasSavedData || _isEditing;

    if (!_initialized && profileState.profile.userId.isNotEmpty) {
      _nameController.text = profileState.profile.name;
      _phoneController.text = profileState.profile.phone;
      _initialized = true;
    }

    String btnText = hasSavedData ? (canEdit ? 'Guardar Cambios' : 'Modificar Mis Datos') : 'Guardar Mis Datos';
    IconData btnIcon = hasSavedData ? (canEdit ? Icons.save_as : Icons.edit) : Icons.save;
    Color btnColor = hasSavedData
        ? (canEdit ? brandConfig.buttonColor : primaryColor)
        : brandConfig.buttonColor;

    InputDecoration getDecoration(String label, IconData icon) {
      return InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: canEdit ? primaryColor : Colors.grey),
        filled: true,
        fillColor: canEdit ? brandConfig.effectiveInputBgColor : (brandConfig.ciudadanaSurfaceMode == 'dark' ? Colors.grey.shade800 : Colors.grey.shade200),
        labelStyle: TextStyle(
          color: canEdit ? primaryColor : Colors.grey.shade700,
          fontWeight: canEdit ? FontWeight.bold : FontWeight.normal,
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: canEdit ? primaryColor.withOpacity(0.3) : Colors.transparent),
          borderRadius: BorderRadius.circular(10),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: primaryColor, width: 2),
          borderRadius: BorderRadius.circular(10),
        ),
        disabledBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: Colors.transparent),
          borderRadius: BorderRadius.circular(10),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            canEdit
                ? 'Ingresa tus datos personales. Se guardarán en tu dispositivo de forma segura.'
                : 'Tus datos están guardados de forma segura en este dispositivo.',
            style: const TextStyle(color: Colors.blueGrey, fontSize: 14),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _nameController,
            readOnly: !canEdit,
            style: TextStyle(
              color: canEdit ? Colors.black : Colors.black54,
              fontWeight: canEdit ? FontWeight.normal : FontWeight.bold,
            ),
            decoration: getDecoration('Nombres y Apellidos', Icons.person),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            readOnly: !canEdit,
            style: TextStyle(
              color: canEdit ? Colors.black : Colors.black54,
              fontWeight: canEdit ? FontWeight.normal : FontWeight.bold,
            ),
            decoration: getDecoration('Teléfono de Contacto', Icons.phone),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () async {
              FocusScope.of(context).unfocus();
              if (!canEdit) {
                setState(() {
                  _isEditing = true;
                });
                return;
              }

              await ref.read(profileProvider.notifier).updateProfile(
                    _nameController.text.trim(),
                    _phoneController.text.trim(),
                  );
              if (mounted) {
                setState(() {
                  _isEditing = false;
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Datos guardados correctamente')),
                );
              }
            },
            icon: Icon(btnIcon),
            label: Text(btnText),
            style: ElevatedButton.styleFrom(
              backgroundColor: btnColor,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          if (!kIsWeb) ...[
            const SizedBox(height: 22),
            const Divider(),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blueGrey.withOpacity(0.06),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.blueGrey.withOpacity(0.22)),
              ),
              child: Row(
                children: [
                  Icon(Icons.dns_outlined, color: primaryColor, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          brandConfig.institutionName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          baseUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, color: Colors.blueGrey),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => showServerLinkDialog(context, ref),
                    child: const Text('Cambiar'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
