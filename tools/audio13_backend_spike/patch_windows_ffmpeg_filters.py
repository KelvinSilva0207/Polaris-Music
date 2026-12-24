#!/usr/bin/env python3
"""AUDIO-12 (preparado, NO EJECUTADO en produccion).

Parchea SOLO una copia aislada de `media-kit/libmpv-win32-audio-build`
(`packages/ffmpeg.cmake`) para habilitar los filtros DSP necesarios para
Polaris Music, conservando --disable-gpl --disable-nonfree --enable-version3.

Uso:
  python patch_windows_ffmpeg_filters.py <ruta_a_copia_aislada>/packages/ffmpeg.cmake

No descarga nada, no instala toolchains, no modifica binarios ni el arbol de
produccion. Requiere revision humana del diff antes de compilar.
"""
import sys
from pathlib import Path

REQUIRED_FILTERS = [
    # Cadena base de EqualizerDsp (AUDIO-05..10)
    "volume",
    "equalizer",
    "alimiter",
    "bass",
    "treble",
    # Subharmonic / filtrado auxiliar (EqualizerDsp._subGraph y parametrico)
    "lowpass",
    "highpass",
    "asplit",
    "amix",
    "asetrate",
    "atempo",
    # Plomeria del grafo lavfi (usualmente auto-habilitada; se explicita)
    "aresample",
    "aformat",
    "abuffer",
    "abuffersink",
    "anull",
]

# Extensiones de AppConstants.audioExtensions no cubiertas explicitamente por la
# receta original de media-kit (se anaden solo decodificadores/demuxers nativos,
# sin components GPL).
EXTRA_CODECS = [
    ("--enable-demuxer=caf", "# --enable-demuxer=caf (AUDIO-12: AppConstants.audioExtensions)"),
    ("--enable-decoder=amrnb", "# --enable-decoder=amrnb (AUDIO-12)"),
    ("--enable-decoder=amrwb", "# --enable-decoder=amrwb (AUDIO-12)"),
    ("--enable-decoder=speex", "# --enable-decoder=speex (AUDIO-12)"),
]

ANCHOR = "--enable-filter=equalizer"


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    path = Path(sys.argv[1])
    text = path.read_text(encoding="utf-8")
    if ANCHOR not in text:
        raise SystemExit(f"No se encontro ancla '{ANCHOR}' en {path}")
    if "--disable-gpl" not in text or "--disable-nonfree" not in text:
        raise SystemExit("La receta no conserva --disable-gpl/--disable-nonfree; revision manual requerida")

    filter_lines = "\n".join(
        f"        --enable-filter={name}" + ("  # ya presente" if name == "equalizer" else "  # AUDIO-12: Polaris DSP")
        for name in REQUIRED_FILTERS
        if name != "equalizer"
    )

    # Reemplaza '--enable-filter=overlay\n        --enable-filter=equalizer' por el bloque ampliado.
    old = "        --enable-filter=overlay\n        --enable-filter=equalizer"
    if old not in text:
        raise SystemExit("Bloque de filtros esperado no encontrado; no se aplica parche ciego")
    new = "        --enable-filter=overlay\n        --enable-filter=equalizer\n" + filter_lines
    text = text.replace(old, new, 1)

    # Codecs adicionales opcionales (anclados al bloque de protocolos, sin duplicar).
    for flag, comment in EXTRA_CODECS:
        if flag not in text:
            text = text.replace(
                "        --enable-network",
                f"        {flag} {comment}\n        --enable-network",
                1,
            )

    backup = path.with_suffix(path.suffix + ".audio12.bak")
    if not backup.exists():
        backup.write_text(path.read_text(encoding="utf-8"), encoding="utf-8")
    path.write_text(text, encoding="utf-8")
    print(f"Parche aplicado a copia aislada: {path}")
    print(f"Backup: {backup}")
    print("NO COMPILADO / NO VALIDADO por este script. Revisar diff y ejecutar verify_pcm_and_manifest.ps1.")


if __name__ == "__main__":
    main()
