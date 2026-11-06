"""Fuente de Luz SS: contenedor Streamlit del frontend React compilado."""
from pathlib import Path
import streamlit as st
import streamlit.components.v1 as components

st.set_page_config(
    page_title="Fuente de Luz SS", layout="wide", initial_sidebar_state="collapsed"
)
st.markdown(
    """<style>
    .block-container {padding: 0.5rem 0.5rem 0; max-width: 100%;}
    iframe {border: 0;}
    </style>""",
    unsafe_allow_html=True,
)
frontend = Path(__file__).resolve().parent / "streamlit_frontend"
if not (frontend / "index.html").is_file():
    st.error("Falta el frontend compilado. Incluye streamlit_frontend/ del paquete entregado.")
    st.stop()

fuente_luz = components.declare_component("fuente_luz_ss", path=str(frontend))
fuente_luz(default=None, key="fuente_luz_ss_app")
