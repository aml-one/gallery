import 'dart:io';

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

import '../core/app_version.dart';
import '../core/gallery_prefs.dart';
import '../services/air_grab_session.dart';
import '../services/drop_listen.dart';
import '../widgets/drop_share.dart';
import 'settings_fun_facts_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  DropAcceptMode _drop = DropAcceptMode.ask;
  String _deviceName = '';

  @override
  void initState() {
    super.initState();
    _drop = GalleryPrefs.dropAcceptMode;
    _deviceName = GalleryPrefs.hasDropDisplayName
        ? GalleryPrefs.dropDisplayName
        : '';
  }

  @override
  Widget build(BuildContext context) {
    final muted = AmlTheme.mutedOf(context);
    final ink = AmlTheme.inkOf(context);
    return SettingsPageScaffold(
      title: 'Settings',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
        children: [
          SettingsAboutHero(
            productName: 'Gallery',
            versionLabel: kAppVersionLabel,
            creditLabel: 'AmL Systems',
            semanticsLabel: 'Gallery',
          ),
          const SizedBox(height: 20),
          SettingsCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Text(
                  'OneDrop',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
              SettingsListTile(
                leading: settingsPastelIcon(
                  Icons.phonelink_ring_rounded,
                  'Device name',
                  iconColor: AmlTheme.sky,
                ),
                title: const Text('This device'),
                subtitle: _deviceName.isEmpty
                    ? 'Tap to name this phone for OneDrop'
                    : _deviceName,
                trailing: Icon(
                  Icons.edit_rounded,
                  color: muted,
                ),
                onTap: () async {
                  final saved = await showDropNameDialog(
                    context,
                    editing: true,
                  );
                  if (!saved || !mounted) return;
                  setState(() => _deviceName = GalleryPrefs.dropDisplayName);
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: Text(
                  'Upon receiving OneDrop request',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: ink,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: SettingsChoicePicker<DropAcceptMode>(
                  accent: AmlTheme.sky,
                  selected: _drop,
                  onSelected: (value) async {
                    await GalleryPrefs.setDropAcceptMode(value);
                    setState(() => _drop = value);
                  },
                  choices: const [
                    SettingsChoice(
                      value: DropAcceptMode.ask,
                      label: 'Ask',
                      icon: Icons.front_hand_rounded,
                    ),
                    SettingsChoice(
                      value: DropAcceptMode.known,
                      label: 'Known',
                      icon: Icons.people_alt_rounded,
                    ),
                    SettingsChoice(
                      value: DropAcceptMode.everyone,
                      label: 'Everyone',
                      icon: Icons.public_rounded,
                      accent: Color(0xFFE53935),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _DropModeLine(
                      selected: _drop == DropAcceptMode.ask,
                      title: 'Ask',
                      body:
                          'Confirm every incoming send. The first accept makes that device known.',
                    ),
                    const SizedBox(height: 8),
                    _DropModeLine(
                      selected: _drop == DropAcceptMode.known,
                      title: 'Known',
                      body:
                          'Auto-accept from devices that have already sent you something. Unknown peers still ask.',
                    ),
                    const SizedBox(height: 8),
                    _DropModeLine(
                      selected: _drop == DropAcceptMode.everyone,
                      title: 'Everyone',
                      body:
                          'Anyone nearby can send into this gallery. A chip shows while listening.',
                    ),
                  ],
                ),
              ),
              if (Platform.isAndroid)
                SettingsSwitchTile(
                  secondary: settingsPastelIcon(
                    Icons.sensors_rounded,
                    'listen',
                    iconColor: AmlTheme.sky,
                  ),
                  title: const Text('Listen in the background'),
                  subtitle:
                      'A quiet notification broadcasts this phone over Bluetooth so nearby OneDrop devices can find it',
                  value: GalleryPrefs.listenInBackground,
                  onChanged: (value) async {
                    await DropListen.instance.setEnabled(value);
                    if (mounted) setState(() {});
                  },
                ),
              SettingsSwitchTile(
                secondary: settingsPastelIcon(
                  Icons.front_hand_rounded,
                  'air grab',
                  iconColor: AmlTheme.violet,
                ),
                title: const Text('Use AirGrab for transfer…'),
                subtitle:
                    'Turn on to grab photos toward a nearby screen. A white glow marks the device that can receive.',
                value: GalleryPrefs.airGrabEnabled,
                onChanged: (on) async {
                  await AirGrabSession.instance.setEnabled(on);
                  if (mounted) setState(() {});
                },
              ),
              for (final peer in GalleryPrefs.knownPeers)
                SettingsListTile(
                  leading: settingsPastelIcon(Icons.devices_rounded, peer.name),
                  title: Text(peer.name),
                  subtitle: 'Known sender',
                  trailing: IconButton(
                    tooltip: 'Forget',
                    onPressed: () async {
                      await GalleryPrefs.forgetPeer(peer.id);
                      setState(() {});
                    },
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SettingsCard(
            children: [
              SettingsSwitchTile(
                secondary: settingsPastelIcon(
                  Icons.cloud_outlined,
                  'cloud',
                  iconColor: AmlTheme.violet,
                ),
                title: const Text('Cloud backup'),
                subtitle: 'Coming later',
                value: false,
                onChanged: null,
              ),
            ],
          ),
          const SizedBox(height: 22),
          SettingsSection(
            title: 'About',
            child: SettingsCard(
              children: [
                SettingsNavTile(
                  icon: Icons.auto_awesome_rounded,
                  title: 'Fun facts',
                  subtitle: 'Lines of code, screens, and other trivia',
                  showChevron: true,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SettingsFunFactsScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DropModeLine extends StatelessWidget {
  const _DropModeLine({
    required this.selected,
    required this.title,
    required this.body,
  });

  final bool selected;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final ink = AmlTheme.inkOf(context);
    final muted = AmlTheme.mutedOf(context);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$title  ',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              height: 1.35,
              color: selected ? ink : muted,
            ),
          ),
          TextSpan(
            text: body,
            style: TextStyle(
              fontWeight: FontWeight.w500,
              fontSize: 13,
              height: 1.35,
              color: selected ? ink.withValues(alpha: 0.78) : muted,
            ),
          ),
        ],
      ),
    );
  }
}
