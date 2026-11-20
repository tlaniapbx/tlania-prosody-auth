-- Instalado por issabel-prosody-auth (Prosody 13).
-- HTTPS para el endpoint WebSocket (wss://<server>:5281/xmpp-websocket).
-- Prosody permite las peticiones de origen cruzado con su política CORS por defecto, por lo que la
-- opción obsoleta cross_domain_websocket no se usa.
https_ports = { 5281 }
-- Prosody 13 prefiere los certificados de su propio directorio sobre
-- https_certificate, por lo que el certificado del servicio se establece explícitamente con
-- https_ssl. El issabel.crt/key del paquete es legible por el usuario prosody
-- (el asterisk.pem de Asterisk no lo es).
https_ssl = {
	certificate = "/etc/pki/prosody/issabel.crt";
	key = "/etc/pki/prosody/issabel.key";
}
