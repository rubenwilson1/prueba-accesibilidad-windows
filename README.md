# Prueba de accesibilidad (fixture ficticio)

Prueba técnica aislada para comprobar si la API estándar de accesibilidad de
Windows (UIA, la misma que usan los lectores de pantalla) permite a una
aplicación nativa leer y manejar una página de chat abierta en Chrome real.

- Usa una página de chat ficticia incluida en este repositorio (`fixture.html`).
- No usa WhatsApp, ni cuentas, ni datos reales. Los nombres de los chats son
  inventados.
- No contiene código de ninguna aplicación real ni modifica ninguna.

Qué comprueba:
- Lectura del árbol de accesibilidad (chats, mensajes, campo de escritura,
  botón Enviar).
- Apertura del menú de un mensaje en un paso (Invoke) con dos técnicas de
  ocultación del botón.
- Comportamiento del foco al enfocar un mensaje y al cerrar el menú con Escape.
- Escritura en el campo de texto mediante ValuePattern.

Cómo se ejecuta:
- En GitHub Actions: pestaña Actions, flujo "Prueba accesibilidad Windows",
  botón "Run workflow". Los resultados quedan en el registro del trabajo y como
  artefacto `resultados-prueba`.
- En un PC con Windows y Chrome: ver `LEEME.txt`.
