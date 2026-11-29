# Reglas de RTL

1. **Usa la referencia.** Del panel salen los comandos y el modo de vídeo; de
   DSI y D-PHY, los paquetes y las transiciones LP/HS. Las capturas sirven
   para comparar. Distingue datos medidos, referencia y decisiones candidatas.
2. **Mantén el diseño legible.** Un flanco por defecto; si el bloque usa ambos,
   conserva su contrato y comprueba el medio ciclo. Deja claros el reset, los
   cruces de reloj y quién controla cada salida. Separa módulos solo si ayuda a
   entenderlos o verificarlos.
3. **Prueba el comportamiento.** Reutiliza el banco y comprueba paquetes,
   pausas y estados de los pads en arranque, tráfico y fallo. Los archivos
   generados van en `build/`.
4. **Verifica en el conector.** Síntesis y simulación son verificaciones
   digitales. Los niveles, la fase y la terminación se comprueban en el nodo
   del panel. La prueba de funcionamiento es ver las barras.
