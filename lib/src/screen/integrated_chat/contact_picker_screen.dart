import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart' show Contact, PermissionStatus;
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_metadata.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Device-contact picker for sharing a `CONTACT` message in chat. Pops with
/// a [ContactMetadata] once the user picks someone (and, if that contact
/// has more than one phone number, which one to share), or null if they
/// back out without picking.
class ContactPickerScreen extends StatefulWidget {
  const ContactPickerScreen({super.key});

  @override
  State<ContactPickerScreen> createState() => _ContactPickerScreenState();
}

class _ContactPickerScreenState extends State<ContactPickerScreen> {
  final _searchController = TextEditingController();
  bool _loading = true;
  PermissionStatus _permissionStatus = PermissionStatus.denied;
  List<Contact> _contacts = [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
    _searchController.addListener(() {
      setState(() => _query = _searchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final result = await context
        .read<IntegratedChatProvider>()
        .loadContactsForSharing();
    if (!mounted) return;
    setState(() {
      _permissionStatus = result.permissionStatus;
      _contacts = result.contacts;
      _loading = false;
    });
  }

  bool get _permissionGranted =>
      _permissionStatus == PermissionStatus.granted ||
      _permissionStatus == PermissionStatus.limited;

  static String _digitsOnly(String value) =>
      value.replaceAll(RegExp(r'[^0-9]'), '');

  List<Contact> get _filtered {
    if (_query.isEmpty) return _contacts;
    final digitQuery = _digitsOnly(_query);
    return _contacts.where((c) {
      final name = (c.displayName ?? '').toLowerCase();
      if (name.contains(_query)) return true;
      if (digitQuery.isEmpty) return false;
      return c.phones.any((p) => _digitsOnly(p.number).contains(digitQuery));
    }).toList();
  }

  Future<void> _pick(Contact contact) async {
    final phones = contact.phones
        .map((p) => p.number.trim())
        .where((n) => n.isNotEmpty)
        .toList();
    if (phones.isEmpty) return;

    var primary = phones.first;
    if (phones.length > 1) {
      final chosen = await _choosePhoneSheet(phones);
      if (chosen == null) return;
      primary = chosen;
    }
    if (!mounted) return;

    final name = (contact.displayName ?? '').trim();
    Navigator.pop(
      context,
      ContactMetadata(
        fullName: name.isNotEmpty ? name : primary,
        phone: primary,
        phones: phones.take(10).toList(),
        email: contact.emails.isNotEmpty ? contact.emails.first.address : null,
        organization: contact.organizations.isNotEmpty
            ? contact.organizations.first.name
            : null,
      ),
    );
  }

  Future<String?> _choosePhoneSheet(List<String> phones) {
    final colors = context.appColors;
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: colors.bottomsheetbgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: customText(
                  title: 'Share which number?',
                  fontWeight: FontWeight.w600,
                  color: colors.headingColor,
                ),
              ),
              for (final phone in phones)
                ListTile(
                  leading: Icon(Icons.phone, color: colors.chatIconColor),
                  title: customText(title: phone, color: colors.headingColor),
                  onTap: () => Navigator.pop(sheetContext, phone),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        iconTheme: IconThemeData(color: colors.headingColor),
        title: customText(
          title: 'Share Contact',
          color: colors.headingColor,
          fontWeight: FontWeight.w600,
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : !_permissionGranted
          ? _buildPermissionDenied(colors)
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    controller: _searchController,
                    style: TextStyle(color: colors.headingColor),
                    decoration: InputDecoration(
                      hintText: 'Search contacts',
                      hintStyle: TextStyle(color: colors.subTitleColor),
                      prefixIcon: Icon(
                        Icons.search,
                        color: colors.subTitleColor,
                      ),
                      filled: true,
                      fillColor: colors.bottomsheerCard1Color,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _filtered.isEmpty
                      ? Center(
                          child: customText(
                            title: 'No contacts found',
                            color: colors.subTitleColor,
                          ),
                        )
                      : ListView.builder(
                          itemCount: _filtered.length,
                          itemBuilder: (context, index) {
                            final contact = _filtered[index];
                            final name = (contact.displayName ?? '').trim();
                            final phone = contact.phones.isNotEmpty
                                ? contact.phones.first.number
                                : '';
                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor: colors.chatIconColor
                                    ?.withValues(alpha: 0.15),
                                child: Text(
                                  name.isNotEmpty
                                      ? name[0].toUpperCase()
                                      : '?',
                                  style: TextStyle(color: colors.chatIconColor),
                                ),
                              ),
                              title: customText(
                                title: name.isNotEmpty ? name : 'Unknown',
                                color: colors.headingColor,
                                fontWeight: FontWeight.w600,
                              ),
                              subtitle: customText(
                                title: phone,
                                color: colors.subTitleColor,
                                maxlines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              enabled: contact.phones.isNotEmpty,
                              onTap: contact.phones.isEmpty
                                  ? null
                                  : () => _pick(contact),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildPermissionDenied(AppColors colors) {
    final permanentlyDenied =
        _permissionStatus == PermissionStatus.permanentlyDenied ||
        _permissionStatus == PermissionStatus.restricted;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            customText(
              title: 'Contacts permission is needed to share a contact',
              color: colors.subTitleColor,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () async {
                if (permanentlyDenied) {
                  await context.read<IntegratedChatProvider>().openContactsSettings();
                } else {
                  setState(() => _loading = true);
                  await _load();
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.selectedNavTabColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                elevation: 0,
              ),
              child: customText(
                title: permanentlyDenied ? 'Open Settings' : 'Allow Access',
                color: colors.buttonTextColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
