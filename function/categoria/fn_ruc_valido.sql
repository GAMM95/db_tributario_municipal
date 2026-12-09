CREATE OR ALTER FUNCTION cat.fun_ruc_valido(@Ruc VARCHAR(11))
    RETURNS BIT
AS
BEGIN
    IF @Ruc IS NULL OR LEN(@Ruc) <> 11 OR @Ruc LIKE '%[^0-9]%'
        RETURN 0;
    IF LEFT(@Ruc, 2) NOT IN ('10', '15', '16', '17', '20')
        RETURN 0;

    DECLARE @Suma INT =
        CAST(SUBSTRING(@Ruc, 1, 1) AS INT) * 5 + CAST(SUBSTRING(@Ruc, 2, 1) AS INT) * 4
            + CAST(SUBSTRING(@Ruc, 3, 1) AS INT) * 3 + CAST(SUBSTRING(@Ruc, 4, 1) AS INT) * 2
            + CAST(SUBSTRING(@Ruc, 5, 1) AS INT) * 7 + CAST(SUBSTRING(@Ruc, 6, 1) AS INT) * 6
            + CAST(SUBSTRING(@Ruc, 7, 1) AS INT) * 5 + CAST(SUBSTRING(@Ruc, 8, 1) AS INT) * 4
            + CAST(SUBSTRING(@Ruc, 9, 1) AS INT) * 3 + CAST(SUBSTRING(@Ruc, 10, 1) AS INT) * 2;
    DECLARE @Digito INT = 11 - (@Suma % 11);
    IF @Digito = 10
        SET @Digito = 0;
    ELSE
        IF @Digito = 11 SET @Digito = 1;

    RETURN IIF(@Digito = CAST(SUBSTRING(@Ruc, 11, 1) AS INT), 1, 0);
END

