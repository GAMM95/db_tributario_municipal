/*==============================================================================
  4. seg.sp_usuarios
     La clave llega SIEMPRE ya cifrada desde el backend (nunca texto plano) y no se audita.
     @Tipo 1 : registra. Requiere @IdPersona (natural, activa, sin usuario), @Username, @PasswordHash;
               opcional @Correo y @IdRol. Queda con "debe cambiar clave" = 1
     @Tipo 2 : actualiza @Correo y/o @IdPersona (NULL conserva el valor actual); el username no cambia
     @Tipo 3 : busca por @Buscar (usuario, correo, nombre o documento), opcional @Activo (máx. 200)
     @Tipo 4 : activa / desactiva (@Activo)
     @Tipo 5 : bloquea / desbloquea (@Bloqueado); al desbloquear reinicia los intentos fallidos
     @Tipo 6 : cambia la clave (@PasswordHash). @DebeCambiarClave: por defecto 0 si el usuario
               cambia su propia clave y 1 si otro la restablece
     @Usuario = quien ejecuta la acción (activo y no bloqueado) en 1, 2, 4, 5 y 6
==============================================================================*/
CREATE OR ALTER PROCEDURE seg.sp_usuarios
    @Tipo              TINYINT,
    @IdUsuario         INT           = NULL,
    @IdPersona         INT           = NULL,
    @Username          VARCHAR(50)   = NULL,
    @PasswordHash      VARCHAR(255)  = NULL,
    @Correo            NVARCHAR(120) = NULL,
    @IdRol             SMALLINT      = NULL,
    @Activo            BIT           = NULL,
    @Bloqueado         BIT           = NULL,
    @DebeCambiarClave  BIT           = NULL,
    @Buscar            NVARCHAR(100) = NULL,
    @Usuario           INT           = NULL,
    @Mensaje           NVARCHAR(500) = NULL OUTPUT,
    @Respuesta         INT           = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Mensaje   = N'';
    SET @Respuesta = 0;

    DECLARE @Esquema SYSNAME = N'seg', @Tabla SYSNAME = N'usuario';
    DECLARE @PkValor VARCHAR(60), @Accion CHAR(1);
    DECLARE @Campos seg.CamposAuditoria;
    DECLARE @TranPropia BIT = 0;
    DECLARE @Patron NVARCHAR(200);
    DECLARE @PersonaTxt NVARCHAR(300), @RolTxt NVARCHAR(80);
    DECLARE @CorreoNuevo NVARCHAR(120), @ActivoNuevo BIT, @BloqueadoNuevo BIT, @DebeNuevo BIT;

    DECLARE @Act TABLE (
        id_persona INT, persona NVARCHAR(300), username VARCHAR(50), correo NVARCHAR(120),
        activo BIT, bloqueado BIT, debe_cambiar_clave BIT);

    BEGIN TRY
        IF @Tipo IS NULL OR @Tipo NOT IN (1, 2, 3, 4, 5, 6)
            THROW 50160, N'Tipo de operación inválido.', 1;

        SET @Username = LOWER(NULLIF(LTRIM(RTRIM(@Username)), ''));
        SET @Correo   = NULLIF(LTRIM(RTRIM(@Correo)), N'');
        SET @Buscar   = NULLIF(LTRIM(RTRIM(@Buscar)), N'');

        IF @Tipo IN (1, 2, 4, 5, 6)
           AND NOT EXISTS (SELECT 1 FROM seg.usuario WHERE id_usuario = @Usuario AND activo = 1 AND bloqueado = 0)
            THROW 50161, N'Usuario no válido, inactivo o bloqueado.', 1;

        /********** TIPO 3: BUSCAR **********/
        IF @Tipo = 3
        BEGIN
            SET @Patron = CASE WHEN @Buscar IS NULL THEN NULL
                               ELSE N'%' + REPLACE(REPLACE(REPLACE(@Buscar, N'\', N'\\'), N'%', N'\%'), N'_', N'\_') + N'%' END;

            IF NOT EXISTS (SELECT 1 FROM seg.vw_usuario v
                           WHERE (@Patron IS NULL OR v.username LIKE @Patron ESCAPE N'\' OR v.correo LIKE @Patron ESCAPE N'\'
                                                  OR v.persona LIKE @Patron ESCAPE N'\' OR v.numero_documento LIKE @Patron ESCAPE N'\')
                             AND (@Activo IS NULL OR v.activo = @Activo))
                THROW 50162, N'No se encontraron coincidencias.', 1;

            SELECT TOP (200) v.id_usuario, v.username, v.correo, v.persona, v.numero_documento, v.roles,
                             v.activo, v.bloqueado, v.debe_cambiar_clave, v.ultimo_acceso
            FROM seg.vw_usuario v
            WHERE (@Patron IS NULL OR v.username LIKE @Patron ESCAPE N'\' OR v.correo LIKE @Patron ESCAPE N'\'
                                   OR v.persona LIKE @Patron ESCAPE N'\' OR v.numero_documento LIKE @Patron ESCAPE N'\')
              AND (@Activo IS NULL OR v.activo = @Activo)
            ORDER BY v.username;

            SET @Mensaje   = N'Búsqueda exitosa.';
            SET @Respuesta = 1;
            RETURN;
        END

        /********** TIPOS 1, 2, 4, 5 y 6 **********/
        IF @Tipo = 1
            SET @IdUsuario = NULL;

        IF @Tipo IN (2, 4, 5, 6)
        BEGIN
            IF @IdUsuario IS NULL
                THROW 50163, N'Debe indicar el usuario.', 1;

            IF @@TRANCOUNT = 0 BEGIN BEGIN TRANSACTION; SET @TranPropia = 1; END

            INSERT @Act
            SELECT u.id_persona, p.nombre_completo, u.username, u.correo, u.activo, u.bloqueado, u.debe_cambiar_clave
            FROM seg.usuario AS u WITH (UPDLOCK, HOLDLOCK)
            LEFT JOIN per.vw_persona AS p ON p.id_persona = u.id_persona
            WHERE u.id_usuario = @IdUsuario;

            IF @@ROWCOUNT = 0
                THROW 50164, N'El usuario no existe.', 1;

            SET @PkValor = CAST(@IdUsuario AS VARCHAR(60));

            -- Valores nuevos: por defecto los actuales
            SELECT @PersonaTxt = persona, @CorreoNuevo = correo, @ActivoNuevo = activo,
                   @BloqueadoNuevo = bloqueado, @DebeNuevo = debe_cambiar_clave
            FROM @Act;
        END

        IF @Tipo = 1          -- REGISTRAR
        BEGIN
            IF @IdPersona IS NULL OR @Username IS NULL OR @PasswordHash IS NULL
                THROW 50165, N'Persona, nombre de usuario y clave son obligatorios.', 1;
            IF LEN(@Username) < 4
                THROW 50166, N'El nombre de usuario debe tener al menos 4 caracteres.', 1;
            IF @Username COLLATE Latin1_General_100_BIN2 LIKE '%[^a-z0-9._-]%'
                THROW 50167, N'El nombre de usuario solo admite letras, números, punto, guion y guion bajo.', 1;
            IF LEN(@PasswordHash) < 20
                THROW 50168, N'La clave debe llegar cifrada (hash).', 1;
            IF EXISTS (SELECT 1 FROM seg.usuario WHERE username = @Username)
                THROW 50169, N'El nombre de usuario ya está registrado.', 1;

            SET @CorreoNuevo = @Correo;
            SET @ActivoNuevo = 1;
            SET @BloqueadoNuevo = 0;
            SET @DebeNuevo = 1;
        END
        ELSE IF @Tipo = 2     -- ACTUALIZAR
        BEGIN
            SET @IdPersona   = ISNULL(@IdPersona, (SELECT id_persona FROM @Act));
            SET @CorreoNuevo = ISNULL(@Correo, @CorreoNuevo);
        END
        ELSE IF @Tipo = 4     -- ACTIVAR / DESACTIVAR
        BEGIN
            IF @Activo IS NULL
                THROW 50170, N'Debe indicar el nuevo estado (@Activo).', 1;
            IF EXISTS (SELECT 1 FROM @Act WHERE activo = @Activo)
                THROW 50171, N'No se detectaron cambios: el usuario ya tiene ese estado.', 1;
            SET @ActivoNuevo = @Activo;
        END
        ELSE IF @Tipo = 5     -- BLOQUEAR / DESBLOQUEAR
        BEGIN
            IF @Bloqueado IS NULL
                THROW 50172, N'Debe indicar el nuevo estado de bloqueo (@Bloqueado).', 1;
            IF EXISTS (SELECT 1 FROM @Act WHERE bloqueado = @Bloqueado)
                THROW 50171, N'No se detectaron cambios: el usuario ya tiene ese estado.', 1;
            SET @BloqueadoNuevo = @Bloqueado;
        END
        ELSE                  -- 6 = CAMBIAR CLAVE
        BEGIN
            IF @PasswordHash IS NULL OR LEN(@PasswordHash) < 20
                THROW 50168, N'La clave debe llegar cifrada (hash).', 1;
            SET @DebeNuevo = ISNULL(@DebeCambiarClave, IIF(@IdUsuario = @Usuario, 0, 1));
        END

        -- Persona y correo (registrar / actualizar)
        IF @Tipo IN (1, 2)
        BEGIN
            IF @IdPersona IS NOT NULL AND (@Tipo = 1 OR @IdPersona <> ISNULL((SELECT id_persona FROM @Act), 0))
            BEGIN
                IF NOT EXISTS (SELECT 1 FROM per.persona WHERE id_persona = @IdPersona)
                    THROW 50173, N'La persona no existe.', 1;
                IF NOT EXISTS (SELECT 1 FROM per.persona WHERE id_persona = @IdPersona AND tipo_persona = 'N' AND activo = 1)
                    THROW 50174, N'La persona debe ser natural y estar activa.', 1;
                IF EXISTS (SELECT 1 FROM seg.usuario WHERE id_persona = @IdPersona AND id_usuario <> ISNULL(@IdUsuario, 0))
                    THROW 50175, N'La persona ya tiene un usuario asignado.', 1;

                SELECT @PersonaTxt = nombre_completo FROM per.vw_persona WHERE id_persona = @IdPersona;
            END
            IF @CorreoNuevo IS NOT NULL
            BEGIN
                IF @CorreoNuevo NOT LIKE '%_@_%._%' OR @CorreoNuevo LIKE '% %'
                    THROW 50176, N'El correo electrónico no es válido.', 1;
                IF EXISTS (SELECT 1 FROM seg.usuario WHERE correo = @CorreoNuevo AND id_usuario <> ISNULL(@IdUsuario, 0))
                    THROW 50177, N'El correo electrónico ya está registrado en otro usuario.', 1;
            END
            IF @Tipo = 1 AND @IdRol IS NOT NULL
            BEGIN
                SELECT @RolTxt = nombre FROM seg.rol WHERE id_rol = @IdRol AND activo = 1;
                IF @@ROWCOUNT = 0
                    THROW 50178, N'El rol no existe o está inactivo.', 1;
            END
        END

        -- Protecciones: no dejar el sistema sin administrador ni auto-bloquearse
        IF (@Tipo = 4 AND @Activo = 0) OR (@Tipo = 5 AND @Bloqueado = 1)
        BEGIN
            IF @IdUsuario = @Usuario
                THROW 50179, N'No puede desactivar ni bloquear su propio usuario.', 1;

            IF EXISTS (SELECT 1 FROM seg.usuario_rol ur JOIN seg.rol r ON r.id_rol = ur.id_rol
                       WHERE ur.id_usuario = @IdUsuario AND r.codigo = 'ADMIN')
               AND NOT EXISTS (SELECT 1 FROM seg.usuario u2
                               JOIN seg.usuario_rol ur2 ON ur2.id_usuario = u2.id_usuario
                               JOIN seg.rol r2 ON r2.id_rol = ur2.id_rol
                               WHERE r2.codigo = 'ADMIN' AND u2.id_usuario <> @IdUsuario
                                 AND u2.activo = 1 AND u2.bloqueado = 0)
                THROW 50180, N'No se puede desactivar ni bloquear al único administrador activo.', 1;
        END

        -- Campos a auditar (la clave nunca se guarda; solo se deja constancia del cambio)
        INSERT @Campos (Orden, Campo, ValorAntes, ValorDespues)
        SELECT v.Orden, v.Campo, v.Antes, v.Despues
        FROM (VALUES (1)) AS d (x)
        LEFT JOIN @Act AS a ON 1 = 1
        CROSS APPLY (VALUES
            (1, N'Persona',  ISNULL(a.persona, CASE WHEN a.username IS NOT NULL THEN N'(sin persona)' END),
                             ISNULL(@PersonaTxt, N'(sin persona)')),
            (2, N'Usuario',  a.username, ISNULL(a.username, @Username)),
            (3, N'Correo',   a.correo,   @CorreoNuevo),
            (4, N'Estado',   CASE a.activo      WHEN 1 THEN N'Activo' WHEN 0 THEN N'Inactivo' END,
                             CASE @ActivoNuevo  WHEN 1 THEN N'Activo' WHEN 0 THEN N'Inactivo' END),
            (5, N'Bloqueado', CASE a.bloqueado     WHEN 1 THEN N'Sí' WHEN 0 THEN N'No' END,
                              CASE @BloqueadoNuevo WHEN 1 THEN N'Sí' WHEN 0 THEN N'No' END),
            (6, N'Debe cambiar clave', CASE a.debe_cambiar_clave WHEN 1 THEN N'Sí' WHEN 0 THEN N'No' END,
                                       CASE @DebeNuevo           WHEN 1 THEN N'Sí' WHEN 0 THEN N'No' END),
            (7, N'Clave', CASE WHEN @Tipo = 6 THEN N'(anterior)' END, N'(definida / actualizada)'),
            (8, N'Rol',   CAST(NULL AS NVARCHAR(80)), @RolTxt)
        ) AS v (Orden, Campo, Antes, Despues)
        WHERE v.Orden <= 6
           OR (v.Orden = 7 AND @Tipo IN (1, 6))
           OR (v.Orden = 8 AND @RolTxt IS NOT NULL);

        IF @Tipo IN (2, 4, 5, 6)
           AND NOT EXISTS (SELECT 1 FROM seg.fn_ArmarAuditoria('U', @Campos) WHERE ValorAntes IS NOT NULL)
            THROW 50171, N'No se detectaron cambios.', 1;

        -- Operación
        IF @Tipo = 1
        BEGIN
            IF @@TRANCOUNT = 0 BEGIN BEGIN TRANSACTION; SET @TranPropia = 1; END

            INSERT seg.usuario (id_persona, username, password_hash, correo, debe_cambiar_clave)
            VALUES (@IdPersona, @Username, @PasswordHash, @Correo, 1);

            SET @IdUsuario = CAST(SCOPE_IDENTITY() AS INT);

            IF @IdRol IS NOT NULL
                INSERT seg.usuario_rol (id_usuario, id_rol) VALUES (@IdUsuario, @IdRol);

            SET @Mensaje = N'Usuario registrado.';
        END
        ELSE IF @Tipo = 2
        BEGIN
            UPDATE seg.usuario SET id_persona = @IdPersona, correo = @CorreoNuevo WHERE id_usuario = @IdUsuario;
            SET @Mensaje = N'Usuario actualizado.';
        END
        ELSE IF @Tipo = 4
        BEGIN
            UPDATE seg.usuario SET activo = @Activo WHERE id_usuario = @IdUsuario;
            SET @Mensaje = IIF(@Activo = 1, N'Usuario activado.', N'Usuario desactivado.');
        END
        ELSE IF @Tipo = 5
        BEGIN
            UPDATE seg.usuario
            SET bloqueado = @Bloqueado,
                intentos_fallidos = IIF(@Bloqueado = 0, 0, intentos_fallidos)
            WHERE id_usuario = @IdUsuario;
            SET @Mensaje = IIF(@Bloqueado = 1, N'Usuario bloqueado.', N'Usuario desbloqueado.');
        END
        ELSE
        BEGIN
            UPDATE seg.usuario
            SET password_hash = @PasswordHash, debe_cambiar_clave = @DebeNuevo, intentos_fallidos = 0
            WHERE id_usuario = @IdUsuario;
            SET @Mensaje = N'Clave actualizada.';
        END

        SET @PkValor = CAST(@IdUsuario AS VARCHAR(60));
        SET @Accion  = IIF(@Tipo = 1, 'I', 'U');
        EXEC seg.sp_auditoria @Esquema = @Esquema, @Tabla = @Tabla, @PkValor = @PkValor,
                              @Accion = @Accion, @Usuario = @Usuario, @Campos = @Campos;

        IF @TranPropia = 1 COMMIT TRANSACTION;
        SET @Respuesta = 1;
        RETURN;
    END TRY
    BEGIN CATCH
        IF @TranPropia = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        SET @Respuesta = 0;
        SET @Mensaje = CASE
            WHEN ERROR_NUMBER() BETWEEN 50100 AND 50199 THEN CAST(ERROR_MESSAGE() AS NVARCHAR(500))
            WHEN ERROR_NUMBER() IN (2601, 2627) THEN N'Ya existe un usuario con ese nombre o esa persona ya tiene usuario.'
            WHEN ERROR_NUMBER() = 547 THEN N'La operación viola una relación con otros registros.'
            ELSE N'Error en seg.sp_usuarios (Tipo ' + ISNULL(CAST(@Tipo AS NVARCHAR(3)), N'?') + N'). '
                 + ERROR_MESSAGE() + N' [N.º ' + CAST(ERROR_NUMBER() AS NVARCHAR(10))
                 + N', línea ' + CAST(ERROR_LINE() AS NVARCHAR(10)) + N']'
        END;

        IF @TranPropia = 0 AND XACT_STATE() = -1
            THROW;
    END CATCH
END;
GO

IF NOT EXISTS (SELECT 1 FROM seg.usuario WHERE username = 'admin')
BEGIN
    DECLARE @IdAdmin INT;

    INSERT seg.usuario (id_persona, username, password_hash, debe_cambiar_clave)
    VALUES (NULL, 'admin', '!SIN-CLAVE-ASIGNAR-HASH-CON-TIPO-6!', 1);
    SET @IdAdmin = CAST(SCOPE_IDENTITY() AS INT);

    INSERT seg.usuario_rol (id_usuario, id_rol)
    SELECT @IdAdmin, id_rol FROM seg.rol WHERE codigo = 'ADMIN';
END
GO

select * from seg.usuario