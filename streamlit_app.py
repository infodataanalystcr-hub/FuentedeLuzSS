"""Fuente de Luz SS: contenedor Streamlit del frontend React compilado."""
from html.parser import HTMLParser
from pathlib import Path
import hashlib
import json
import re
import streamlit as st
import streamlit.components.v1 as components

st.set_page_config(page_title="Fuente de Luz SS", layout="wide", initial_sidebar_state="collapsed")
st.markdown(
    """<style>
    .block-container {padding: 0.5rem 0.5rem 0; max-width: 100%;}
    iframe {border: 0;}
    </style>""",
    unsafe_allow_html=True,
)
frontend = Path(__file__).resolve().parent / "streamlit_frontend"
index = frontend / "index.html"
if not index.is_file():
    st.error("Falta el frontend compilado. Sube la carpeta streamlit_frontend/ completa del paquete entregado.")
    st.stop()

class FrontendFiles(HTMLParser):
    def __init__(self):
        super().__init__()
        self.paths = []

    def handle_starttag(self, tag, attrs):
        attributes = dict(attrs)
        value = attributes.get("src") if tag == "script" else attributes.get("href") if tag == "link" else None
        if value and value.startswith(("./assets/", "assets/")):
            self.paths.append(value)

files = FrontendFiles()
files.feed(index.read_text(encoding="utf-8"))
if any(not (frontend / path.removeprefix("./")).is_file() for path in files.paths):
    st.error("La actualización está incompleta: faltan archivos de assets/ que utiliza index.html. Sube streamlit_frontend/ completa y reinicia la aplicación; no cambies Supabase.")
    st.stop()
try:
    manifest = json.loads((frontend / "app-version.json").read_text(encoding="utf-8"))
    release = re.sub(r"[^A-Za-z0-9_]", "_", str(manifest.get("release", "legacy")))
except (OSError, ValueError):
    release = "legacy"

# Validar también los chunks lazy, no solo las referencias iniciales de index.html.
if release != "legacy":
    try:
        asset_manifest = json.loads((frontend / "asset-manifest.json").read_text(encoding="utf-8"))
        if asset_manifest.get("release") != manifest.get("release"):
            raise ValueError("Inventario de otra versión.")
        expected_files = asset_manifest.get("files")
        if not isinstance(expected_files, dict) or not expected_files:
            raise ValueError("Inventario vacío.")
        for relative, digest in expected_files.items():
            asset = (frontend / relative).resolve()
            if not relative.startswith("assets/") or not asset.is_relative_to(frontend.resolve()):
                raise ValueError("Ruta inválida en el inventario.")
            if not asset.is_file() or hashlib.sha256(asset.read_bytes()).hexdigest() != digest:
                raise ValueError("Archivo ausente o de otra compilación.")
    except (OSError, ValueError, TypeError, AttributeError):
        st.error("La actualización está incompleta o mezcla versiones: faltan assets, no coinciden con su inventario o falta asset-manifest.json. Sube streamlit_frontend/ completa del mismo ZIP y reinicia la aplicación.")
        st.stop()

# La ruta del componente cambia por versión para no reutilizar el HTML anterior.
fuente_luz = components.declare_component("fuente_luz_ss_" + release, path=str(frontend))
fuente_luz(default=None, key="fuente_luz_ss_app")
