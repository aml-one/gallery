/// Impeller on Honor / MagicOS samples [AnimatedSampler] textures with
/// Y inverted. Recents and the viewer stay upright; only the send pond
/// shader sees the gallery photo upside down.
bool pondSamplerFlipsY(String manufacturer) {
  final m = manufacturer.trim().toLowerCase();
  return m.contains('honor') || m.contains('huawei');
}
