// Partes compartidas de la referencia. Se definen una sola vez aquí y se insertan en cada
// página donde haya un elemento <div data-componente="..."> (Topbar, Temas, Pestanas,
// OtrasOpciones, Indice). Para agregar un tema u opción, basta con editar TEMAS.
(function () {
  'use strict';

  var SITIO = { titulo: 'Referencia', subtitulo: 'unal_gfx · borrador 0.1' };

  // archivo: null = opción pendiente (se muestra deshabilitada).
  var TEMAS = [
    {
      id: 'carga-rom',
      nombre: 'Cargas desde la ROM',
      descripcion: 'Las seis funciones que copian datos de la ROM de recursos a las memorias de la consola mediante DMA.',
      opciones: [
        { id: 'visual', nombre: 'Referencia visual', archivo: 'carga-rom/visual.html', resumen: 'Referencia visual: fichas por función' },
        { id: 'tecnica', nombre: 'Referencia técnica', archivo: null, resumen: 'Referencia técnica' },
        { id: 'recorrido', nombre: 'Recorrido', archivo: 'carga-rom/recorrido.html', resumen: 'Recorrido: cargar un nivel paso a paso' }
      ]
    },
    {
      id: 'blitter',
      nombre: 'Dibujo inmediato (blitter)',
      descripcion: 'Los comandos que ejecuta el blitter: elegir destino y recorte, dibujar formas y degradados, y copiar imágenes.',
      opciones: [
        { id: 'visual', nombre: 'Referencia visual', archivo: 'blitter/visual.html', resumen: 'Referencia visual: fichas por función' },
        { id: 'tecnica', nombre: 'Referencia técnica', archivo: null, resumen: 'Referencia técnica' },
        { id: 'recorrido', nombre: 'Recorrido', archivo: 'blitter/recorrido.html', resumen: 'Recorrido: componer una imagen paso a paso' }
      ]
    }
  ];

  var PROXIMAMENTE = ['Memorias y arquitectura', 'Ciclo de vida y frame', 'Sprites', 'Fondo y HUD', 'Consultas y errores'];

  var body = document.body;
  var raiz = body.dataset.raiz || '';
  var temaActual = TEMAS.filter(function (t) { return t.id === body.dataset.tema; })[0];

  var PILL = '<span style="font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 999px; background: #EEF1F5; color: #4B5563">pendiente</span>';
  var ETIQUETA = 'font-size: 12px; font-weight: 700; letter-spacing: 0.06em; text-transform: uppercase; color: #4B5563';

  function url(archivo) { return raiz + archivo; }

  function Topbar() {
    return '<div style="min-height: 64px; box-sizing: border-box; padding: 0 24px; display: flex; align-items: center; gap: 16px; flex-wrap: wrap; background: #FFFFFF; border-bottom: 1px solid #E5E7EB; font-family: Inter, system-ui, sans-serif">' +
      '<a href="' + url('index.html') + '" style="display: flex; align-items: baseline; gap: 10px; text-decoration: none; color: #14171C">' +
      '<span style="font-family: \'Space Grotesk\', Inter, sans-serif; font-size: 22px; font-weight: 700">' + SITIO.titulo + '</span>' +
      '<span style="font-family: \'JetBrains Mono\', ui-monospace, monospace; font-size: 13px; color: #4B5563">' + SITIO.subtitulo + '</span></a></div>';
  }

  function Temas(activo) {
    var html = '<div style="display: flex; flex-direction: column; gap: 28px; font-family: Inter, system-ui, sans-serif; color: #14171C">';
    TEMAS.forEach(function (tema, i) {
      html += '<div style="display: flex; flex-direction: column; gap: 2px">' +
        (i === 0 ? '<div style="padding: 0 12px 8px; ' + ETIQUETA + '">Temas</div>' : '') +
        '<div style="padding: 10px 12px; font-size: 15px; font-weight: 700">' + tema.nombre + '</div>';
      tema.opciones.forEach(function (op) {
        var base = 'min-height: 44px; box-sizing: border-box; padding: 0 12px 0 24px; display: flex; align-items: center; gap: 8px; border-radius: 8px; font-size: 14px; text-decoration: none; ';
        if (!op.archivo) {
          html += '<span style="' + base + 'color: #6B7280">' + op.nombre + PILL + '</span>';
          return;
        }
        var on = temaActual === tema && op.id === activo;
        html += '<a href="' + url(op.archivo) + '"' + (on ? ' aria-current="page"' : '') + ' style="' + base +
          (on ? 'font-weight: 600; color: #14171C; background: #EEF1F5' : 'color: #374151') + '">' + op.nombre + '</a>';
      });
      html += '</div>';
    });
    html += '<div style="display: flex; flex-direction: column; gap: 2px"><div style="padding: 0 12px 8px; ' + ETIQUETA + '">Próximamente</div>';
    PROXIMAMENTE.forEach(function (n) { html += '<span style="padding: 8px 12px; font-size: 14px; color: #6B7280">' + n + '</span>'; });
    return html + '</div></div>';
  }

  function Pestanas(activo) {
    var html = '<nav aria-label="Opciones del tema" style="display: flex; gap: 4px; flex-wrap: wrap; border-bottom: 1px solid #D8DEE6; font-family: Inter, system-ui, sans-serif">';
    temaActual.opciones.forEach(function (op) {
      var base = 'min-height: 44px; box-sizing: border-box; padding: 0 16px; display: flex; align-items: center; gap: 8px; font-size: 15px; text-decoration: none; margin-bottom: -1px; ';
      if (!op.archivo) {
        html += '<span style="' + base + 'color: #6B7280">' + op.nombre + PILL + '</span>';
        return;
      }
      var on = op.id === activo;
      html += '<a href="' + url(op.archivo) + '"' + (on ? ' aria-current="page"' : '') + ' style="' + base +
        (on ? 'font-weight: 600; color: #14171C; border-bottom: 3px solid #14171C' : 'color: #374151; border-bottom: 3px solid transparent') + '">' + op.nombre + '</a>';
    });
    return html + '</nav>';
  }

  function OtrasOpciones(activo) {
    var html = '<nav aria-label="Otras opciones del tema" style="display: grid; grid-template-columns: repeat(auto-fit, minmax(min(280px, 100%), 1fr)); gap: 16px; border-top: 1px solid #D8DEE6; padding-top: 32px; font-family: Inter, system-ui, sans-serif">';
    temaActual.opciones.forEach(function (op) {
      if (op.id === activo) return;
      if (!op.archivo) {
        html += '<span style="display: flex; flex-direction: column; gap: 6px; padding: 20px 24px; border: 1px dashed #C9D0DA; border-radius: 12px; color: #6B7280"><span style="font-size: 13px">También en este tema</span><span style="font-size: 17px; font-weight: 600">' + op.resumen + ' · pendiente</span></span>';
        return;
      }
      html += '<a href="' + url(op.archivo) + '" style="display: flex; flex-direction: column; gap: 6px; padding: 20px 24px; border: 1px solid #D8DEE6; border-radius: 12px; background: #FFFFFF; text-decoration: none; color: #14171C"><span style="font-size: 13px; color: #4B5563">También en este tema</span><span style="font-size: 17px; font-weight: 600">' + op.resumen + '</span></a>';
    });
    return html + '</nav>';
  }

  // Lista de temas para la página de inicio.
  function Indice() {
    var html = '<div style="display: grid; grid-template-columns: repeat(auto-fit, minmax(min(320px, 100%), 1fr)); gap: 20px">';
    TEMAS.forEach(function (tema) {
      html += '<section style="background: #FFFFFF; border: 1px solid #D8DEE6; border-radius: 14px; padding: 28px; display: flex; flex-direction: column; gap: 14px">' +
        '<h2 style="margin: 0; font-family: \'Space Grotesk\', Inter, sans-serif; font-size: 24px; font-weight: 700">' + tema.nombre + '</h2>' +
        '<p style="margin: 0; font-size: 15px; line-height: 1.55; color: #374151">' + tema.descripcion + '</p>' +
        '<div style="display: flex; flex-direction: column; gap: 6px">';
      tema.opciones.forEach(function (op) {
        html += op.archivo
          ? '<a href="' + url(op.archivo) + '" style="min-height: 44px; display: flex; align-items: center; font-size: 15px; font-weight: 600">' + op.nombre + ' →</a>'
          : '<span style="min-height: 44px; display: flex; align-items: center; gap: 8px; font-size: 15px; color: #6B7280">' + op.nombre + PILL + '</span>';
      });
      html += '</div></section>';
    });
    return html + '</div>';
  }

  var COMPONENTES = { Topbar: Topbar, Temas: Temas, Pestanas: Pestanas, OtrasOpciones: OtrasOpciones, Indice: Indice };
  Array.prototype.forEach.call(document.querySelectorAll('[data-componente]'), function (el) {
    var f = COMPONENTES[el.dataset.componente];
    if (f) el.outerHTML = f(el.dataset.activo || '');
  });

  // Outline: resalta la sección visible mientras se recorre la página.
  var enlaces = Array.prototype.slice.call(document.querySelectorAll('aside[aria-label="En esta página"] a[href^="#"]'));
  var secciones = enlaces.map(function (a) { return document.getElementById(a.getAttribute('href').slice(1)); });
  if (!enlaces.length || !('IntersectionObserver' in window)) return;
  var principales = enlaces.filter(function (a) { return a.style.paddingLeft !== '24px'; });
  function marcar(id) {
    enlaces.forEach(function (a) {
      var on = a.getAttribute('href') === '#' + id;
      a.style.fontWeight = on ? '600' : '';
      if (principales.indexOf(a) !== -1) a.style.borderLeftColor = on ? '#14171C' : '';
    });
  }
  enlaces.forEach(function (a) { a.style.fontWeight = ''; a.style.borderLeftColor = ''; });
  var observador = new IntersectionObserver(function (entradas) {
    entradas.forEach(function (e) { if (e.isIntersecting) marcar(e.target.id); });
  }, { rootMargin: '-80px 0px -70% 0px' });
  secciones.forEach(function (s) { if (s) observador.observe(s); });
})();
