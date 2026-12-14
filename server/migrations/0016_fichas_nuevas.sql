-- 14/12/2026 · Servidor 1.25.0 · Cuentas nuevas: "¿Ya jugaste en Garage TCG?"
-- Sí → un organizador o el administrador le vincula su ficha.
-- No → al confirmar el Gmail se le crea una ficha nueva (sin torneos).
-- NULL = cuenta de antes de la pregunta (sigue como estaba).
-- Se ejecuta UNA sola vez y ANTES de publicar el servidor 1.25.0:
-- npm.cmd run db:fichas
ALTER TABLE accounts ADD COLUMN played_before INTEGER;
