import 'dart:typed_data';

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

import '../services/vault_service.dart';

class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  final _pin = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit({required bool biometric}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var ok = false;
      if (biometric) {
        ok = await VaultService.unlockWithBiometrics();
      } else if (!await VaultService.hasPin) {
        await VaultService.setPin(_pin.text);
        ok = true;
      } else {
        ok = await VaultService.unlockWithPin(_pin.text);
      }
      if (!mounted) return;
      if (!ok) {
        setState(() => _error = 'Could not unlock');
        return;
      }
      setState(() {});
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPageScaffold(
      title: 'Vault',
      body: VaultService.unlocked ? _openBody() : _lockBody(),
    );
  }

  Widget _lockBody() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 40),
      children: [
        SettingsSurface(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
          child: Column(
            children: [
              settingsPastelIcon(Icons.lock_rounded, 'Vault'),
              const SizedBox(height: 16),
              Text(
                'Private vault',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                  color: AmlTheme.inkOf(context),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Photos in the vault stay on this device, sealed until you unlock.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AmlTheme.mutedOf(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SettingsSurface(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            children: [
              TextField(
                controller: _pin,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'PIN',
                  filled: true,
                  fillColor: AmlTheme.fieldOf(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : () => _submit(biometric: false),
                  child: const Text('Unlock with PIN'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _submit(biometric: true),
                  child: const Text('Use biometrics'),
                ),
              ),
            ],
          ),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 24),
            child: Center(child: BirdLoader(size: 56)),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFE53935),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }

  Widget _openBody() {
    return FutureBuilder(
      future: VaultService.list(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: BirdLoader(size: 64));
        }
        final files = snapshot.data!;
        if (files.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  settingsPastelIcon(Icons.lock_open_rounded, 'empty vault'),
                  const SizedBox(height: 16),
                  Text(
                    'Vault is empty',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                      color: AmlTheme.inkOf(context),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Select photos on Recents, then send them here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AmlTheme.mutedOf(context),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return GridView.builder(
          padding: const EdgeInsets.all(16),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 3,
            crossAxisSpacing: 3,
          ),
          itemCount: files.length,
          itemBuilder: (context, index) {
            return FutureBuilder<Uint8List>(
              future: VaultService.reveal(files[index]),
              builder: (context, bytes) {
                if (!bytes.hasData) {
                  return const ColoredBox(
                    color: Color(0xFFE8F2FE),
                    child: Center(child: BirdLoader(size: 28)),
                  );
                }
                return ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: Image.memory(bytes.data!, fit: BoxFit.cover),
                );
              },
            );
          },
        );
      },
    );
  }
}
