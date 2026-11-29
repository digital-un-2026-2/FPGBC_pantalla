# Referencia visual de `unal_gfx`

Documentación visual de la API gráfica descrita en [`../Referencia de la API.md`](../Referencia%20de%20la%20API.md).

## Cómo verla

Abre **`index.html`** en el navegador (doble clic o arrastrándolo a una pestaña). No necesita servidor ni compilación.

Las fuentes se cargan desde Google Fonts; sin conexión la página usa las fuentes del sistema.

## Estructura

```text
web/
├── index.html            Página de inicio con la lista de temas
├── assets/
│   ├── estilos.css       Estilos compartidos (header y paneles fijos, ejes de las cuadrículas, animaciones)
│   └── layout.js         Partes compartidas: barra superior, temas, pestañas y "otras opciones"
├── carga-rom/            Tema "Cargas desde la ROM"
│   ├── visual.html       Referencia visual: fichas por función
│   └── recorrido.html    Recorrido: cargar un nivel paso a paso
└── blitter/              Tema "Dibujo inmediato (blitter)"
    ├── visual.html       Referencia visual: fichas por función
    └── recorrido.html    Recorrido: componer una imagen paso a paso
```

Cada tema tiene tres opciones: referencia visual, referencia técnica y recorrido. Las partes que se repiten en todas las páginas se definen una sola vez en `assets/layout.js`. Cada página solo marca dónde van con `<div data-componente="...">`.

## Agregar un tema u opción

1. Crea la página en la carpeta del tema, copiando la estructura de una existente. En `<body>` indica `data-raiz`, `data-tema` y `data-opcion`, y deja los `data-componente` del layout.
2. Agrégala a la lista `TEMAS` de `assets/layout.js`. Una opción con `archivo: null` aparece como pendiente.
3. El outline de la derecha ("En esta página") es propio de cada página: enlaza a los `id` de sus secciones.
