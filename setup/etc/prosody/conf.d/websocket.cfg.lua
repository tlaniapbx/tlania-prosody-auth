-- Installed by issabel-prosody-auth (Prosody 13).
-- HTTPS for the WebSocket endpoint (wss://<server>:5281/xmpp-websocket).
-- Cross-origin requests are allowed by Prosody's default CORS policy, so the
-- deprecated cross_domain_websocket option is not used.
https_ports = { 5281 }
-- Prosody 13 prefers certificates from its own directory over
-- https_certificate, so the service certificate is set explicitly with
-- https_ssl. The package's issabel.crt/key are readable by the prosody user
-- (the Asterisk asterisk.pem is not).
https_ssl = {
	certificate = "/etc/pki/prosody/issabel.crt";
	key = "/etc/pki/prosody/issabel.key";
}
