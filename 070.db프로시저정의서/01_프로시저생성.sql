-- 그라인드라이프 070 / 060 설치 후 선택한 개발 DB에서 실행
-- 기존 프로시저는 CREATE OR ALTER로 변경됩니다. 실행 권한은 부여하지 않습니다.
-- GO를 해석하는 SSMS 또는 sqlcmd -b 로 실행하세요.
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
IF TYPE_ID(N'dbo.GL_당첨목록') IS NULL
    EXEC(N'CREATE TYPE dbo.GL_당첨목록 AS TABLE
    (이벤트 bigint NOT NULL, 순번 int NOT NULL, 응모 bigint NOT NULL, 추첨시각 datetime2(3) NOT NULL, PRIMARY KEY (순번), UNIQUE (응모));');
GO
IF TYPE_ID(N'dbo.GL_결재단계목록') IS NULL
    EXEC(N'CREATE TYPE dbo.GL_결재단계목록 AS TABLE
    (순번 int NOT NULL, 결재자 bigint NOT NULL, 상태 nvarchar(24) NOT NULL, 사유 nvarchar(max) NULL, 처리시각 datetime2(3) NULL, PRIMARY KEY (순번));');
GO

-- P-001 · 출처코드별 접근 주소와 인증 참조를 등록한다. 비밀값은 거부한다
CREATE OR ALTER PROCEDURE dbo.GL_P001_출처등록
    @실행주체 nvarchar(180),
    @출처_출처코드 nvarchar(80),
    @출처_서비스명 nvarchar(160),
    @출처_주소 nvarchar(2048),
    @출처_인증참조 nvarchar(80),
    @출처_사용여부 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @출처ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @출처ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @출처_출처코드 IS NULL OR LEN(@출처_출처코드) = 0
        OR @출처_서비스명 IS NULL OR LEN(@출처_서비스명) = 0
        OR @출처_주소 IS NULL OR LEN(@출처_주소) = 0
        OR @출처_사용여부 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-001'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @출처ID = ID
        FROM dbo.[출처] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처코드] = @출처_출처코드;
        IF @출처ID IS NULL OR NOT EXISTS (
            SELECT [출처코드],
                   [서비스명],
                   [주소],
                   [인증참조],
                   [사용여부]
            FROM dbo.[출처] WHERE ID=@출처ID
            INTERSECT
            SELECT @출처_출처코드,
                   @출처_서비스명,
                   @출처_주소,
                   @출처_인증참조,
                   @출처_사용여부
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @출처ID = NULL;




        -- 출처 반영
        SELECT @출처ID = ID
        FROM dbo.[출처] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처코드] = @출처_출처코드;
        IF @출처ID IS NULL
        BEGIN
            INSERT INTO dbo.[출처] ([출처코드], [서비스명], [주소], [인증참조], [사용여부])
            VALUES (@출처_출처코드, @출처_서비스명, @출처_주소, @출처_인증참조, @출처_사용여부);
            SET @출처ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [출처코드],
                   [서비스명],
                   [주소],
                   [인증참조],
                   [사용여부]
            FROM dbo.[출처] WHERE ID=@출처ID
            INTERSECT
            SELECT @출처_출처코드,
                   @출처_서비스명,
                   @출처_주소,
                   @출처_인증참조,
                   @출처_사용여부
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @출처ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-002 · 출처의 작업 종류별 허용 근거를 남긴다. 기존 판정은 보존한다
CREATE OR ALTER PROCEDURE dbo.GL_P002_이용판정기록
    @실행주체 nvarchar(180),
    @이용근거_출처 bigint,
    @이용근거_작업종류 nvarchar(80),
    @이용근거_근거위치 nvarchar(2048),
    @이용근거_허용여부 bit,
    @이용근거_확인자 bigint,
    @이용근거_확인시각 datetime2(3),
    @이용근거_만료시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @이용근거ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @이용근거ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @이용근거_출처 IS NULL
        OR @이용근거_작업종류 IS NULL OR LEN(@이용근거_작업종류) = 0
        OR @이용근거_허용여부 IS NULL
        OR @이용근거_확인자 IS NULL
        OR @이용근거_확인시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-002'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @이용근거ID = ID
        FROM dbo.[이용근거] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @이용근거_출처 AND [작업종류] = @이용근거_작업종류 AND [확인시각] = @이용근거_확인시각;
        IF @이용근거ID IS NULL OR NOT EXISTS (
            SELECT [출처],
                   [작업종류],
                   [근거위치],
                   [허용여부],
                   [확인자],
                   [확인시각],
                   [만료시각]
            FROM dbo.[이용근거] WHERE ID=@이용근거ID
            INTERSECT
            SELECT @이용근거_출처,
                   @이용근거_작업종류,
                   @이용근거_근거위치,
                   @이용근거_허용여부,
                   @이용근거_확인자,
                   @이용근거_확인시각,
                   @이용근거_만료시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @이용근거ID = NULL;




        -- 이용근거 반영
        SELECT @이용근거ID = ID
        FROM dbo.[이용근거] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @이용근거_출처 AND [작업종류] = @이용근거_작업종류 AND [확인시각] = @이용근거_확인시각;
        IF @이용근거ID IS NULL
        BEGIN
            INSERT INTO dbo.[이용근거] (
                [출처],
                [작업종류],
                [근거위치],
                [허용여부],
                [확인자],
                [확인시각],
                [만료시각]
            )
            VALUES (
                @이용근거_출처,
                @이용근거_작업종류,
                @이용근거_근거위치,
                @이용근거_허용여부,
                @이용근거_확인자,
                @이용근거_확인시각,
                @이용근거_만료시각
            );
            SET @이용근거ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [출처],
                   [작업종류],
                   [근거위치],
                   [허용여부],
                   [확인자],
                   [확인시각],
                   [만료시각]
            FROM dbo.[이용근거] WHERE ID=@이용근거ID
            INTERSECT
            SELECT @이용근거_출처,
                   @이용근거_작업종류,
                   @이용근거_근거위치,
                   @이용근거_허용여부,
                   @이용근거_확인자,
                   @이용근거_확인시각,
                   @이용근거_만료시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @이용근거ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-003 · 장비·출처·역할별 활성 여부를 반영한다. 미등록 출처는 거절한다
CREATE OR ALTER PROCEDURE dbo.GL_P003_장비역할지정
    @실행주체 nvarchar(180),
    @수집배정_출처 bigint,
    @수집배정_장비키 nvarchar(80),
    @수집배정_역할 nvarchar(80),
    @수집배정_활성여부 bit,
    @수집배정_기대활성여부 bit,
    @수집배정_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @수집배정ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @수집배정ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수집배정_출처 IS NULL
        OR @수집배정_장비키 IS NULL OR LEN(@수집배정_장비키) = 0
        OR @수집배정_역할 IS NULL OR LEN(@수집배정_역할) = 0
        OR @수집배정_활성여부 IS NULL
        OR @수집배정_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-003'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @수집배정ID = ID
        FROM dbo.[수집배정] WITH (UPDLOCK, HOLDLOCK)
        WHERE [장비키] = @수집배정_장비키 AND [출처] = @수집배정_출처 AND [역할] = @수집배정_역할;
        IF @수집배정ID IS NULL OR NOT EXISTS (
            SELECT [활성여부]
            FROM dbo.[수집배정] WHERE ID=@수집배정ID
            INTERSECT
            SELECT @수집배정_활성여부
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @수집배정ID = NULL;




        -- 수집배정 반영
        SELECT @수집배정ID = ID
        FROM dbo.[수집배정] WITH (UPDLOCK, HOLDLOCK)
        WHERE [장비키] = @수집배정_장비키 AND [출처] = @수집배정_출처 AND [역할] = @수집배정_역할;
        IF @수집배정ID IS NULL
        BEGIN
            IF @수집배정_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[수집배정] ([출처], [장비키], [역할], [활성여부])
            VALUES (@수집배정_출처, @수집배정_장비키, @수집배정_역할, @수집배정_활성여부);
            SET @수집배정ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [활성여부]
            FROM dbo.[수집배정] WHERE ID=@수집배정ID
            INTERSECT
            SELECT @수집배정_활성여부
        )
        BEGIN
            IF @수집배정_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[수집배정]
            SET [활성여부] = @수집배정_활성여부
            WHERE ID = @수집배정ID AND EXISTS (SELECT [활성여부] INTERSECT SELECT @수집배정_기대활성여부);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @수집배정ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-004 · 활성 배정 중 출처 사용이 가능하고 해당 출처의 수집 작업 최신 판정이 유효한 건만 선택한다
CREATE OR ALTER PROCEDURE dbo.GL_P004_가동대상조회
    @실행주체 nvarchar(180),
    @수집배정_장비키 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수집배정_장비키 IS NULL OR LEN(@수집배정_장비키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-004'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[출처],
               r.[장비키],
               r.[역할],
               r.[활성여부]
        INTO #조회범위
        FROM dbo.[수집배정] AS r
        WHERE r.[장비키] = @수집배정_장비키
          AND (r.활성여부=1 AND EXISTS (SELECT 1 FROM dbo.출처 s WHERE s.ID=r.출처 AND s.사용여부=1)
        AND (SELECT TOP (1) CASE WHEN g.만료시각 IS NULL
                OR g.만료시각>@지금 THEN g.허용여부 ELSE 0 END
                FROM dbo.이용근거 g
                WHERE g.출처=r.출처
                AND g.작업종류=N'수집'
                AND g.확인시각<=@지금
                ORDER BY g.확인시각 DESC)=1);
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [출처],
               [장비키],
               [역할],
               [활성여부]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-005 · 배정이 활성일 때 준비 또는 실행으로 등록한다. 재개는 같은 배정의 마지막 실패 실행을 참조한다
CREATE OR ALTER PROCEDURE dbo.GL_P005_실행시작
    @실행주체 nvarchar(180),
    @수집실행_배정 bigint,
    @수집실행_실행키 nvarchar(80),
    @수집실행_이전실행 bigint,
    @수집실행_시작시각 datetime2(3),
    @수집실행_종료시각 datetime2(3),
    @수집실행_상태 nvarchar(24),
    @수집실행_오류내용 nvarchar(max),
    @수집실행_저장건수 int,
    @수집실행_통지건수 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @수집실행ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @수집실행ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수집실행_배정 IS NULL
        OR @수집실행_실행키 IS NULL OR LEN(@수집실행_실행키) = 0
        OR @수집실행_시작시각 IS NULL
        OR @수집실행_상태 IS NULL OR LEN(@수집실행_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-005'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @수집실행ID = ID
        FROM dbo.[수집실행] WITH (UPDLOCK, HOLDLOCK)
        WHERE [실행키] = @수집실행_실행키;
        IF @수집실행ID IS NULL OR NOT EXISTS (
            SELECT [배정],
                   [실행키],
                   [이전실행],
                   [시작시각],
                   [종료시각],
                   [상태],
                   [오류내용],
                   [저장건수],
                   [통지건수]
            FROM dbo.[수집실행] WHERE ID=@수집실행ID
            INTERSECT
            SELECT @수집실행_배정,
                   @수집실행_실행키,
                   @수집실행_이전실행,
                   @수집실행_시작시각,
                   @수집실행_종료시각,
                   @수집실행_상태,
                   @수집실행_오류내용,
                   @수집실행_저장건수,
                   @수집실행_통지건수
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @수집실행ID = NULL;




        IF CASE WHEN (EXISTS (SELECT 1
                FROM dbo.수집배정 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@수집실행_배정
                AND 활성여부=1)
                AND @수집실행_상태 IN (N'준비',N'실행')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 수집실행 반영
        SELECT @수집실행ID = ID
        FROM dbo.[수집실행] WITH (UPDLOCK, HOLDLOCK)
        WHERE [실행키] = @수집실행_실행키;
        IF @수집실행ID IS NULL
        BEGIN
            INSERT INTO dbo.[수집실행] (
                [배정],
                [실행키],
                [이전실행],
                [시작시각],
                [종료시각],
                [상태],
                [오류내용],
                [저장건수],
                [통지건수]
            )
            VALUES (
                @수집실행_배정,
                @수집실행_실행키,
                @수집실행_이전실행,
                @수집실행_시작시각,
                @수집실행_종료시각,
                @수집실행_상태,
                @수집실행_오류내용,
                @수집실행_저장건수,
                @수집실행_통지건수
            );
            SET @수집실행ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [배정],
                   [실행키],
                   [이전실행],
                   [시작시각],
                   [종료시각],
                   [상태],
                   [오류내용],
                   [저장건수],
                   [통지건수]
            FROM dbo.[수집실행] WHERE ID=@수집실행ID
            INTERSECT
            SELECT @수집실행_배정,
                   @수집실행_실행키,
                   @수집실행_이전실행,
                   @수집실행_시작시각,
                   @수집실행_종료시각,
                   @수집실행_상태,
                   @수집실행_오류내용,
                   @수집실행_저장건수,
                   @수집실행_통지건수
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @수집실행ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-006 · 진행 중인 실행만 중지·실패·완료로 바꾼다. 완료 전 해당 실행의 누락과 저장 건수를 대조한다
CREATE OR ALTER PROCEDURE dbo.GL_P006_실행마감
    @실행주체 nvarchar(180),
    @수집실행_ID bigint,
    @수집실행_종료시각 datetime2(3),
    @수집실행_상태 nvarchar(24),
    @수집실행_오류내용 nvarchar(max),
    @수집실행_저장건수 int,
    @수집실행_통지건수 int,
    @수집실행_기대종료시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @수집실행ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @수집실행ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수집실행_ID IS NULL
        OR @수집실행_상태 IS NULL OR LEN(@수집실행_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-006'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @수집실행ID = ID
        FROM dbo.[수집실행] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @수집실행_ID;
        IF @수집실행ID IS NULL OR NOT EXISTS (
            SELECT [상태],
                   [종료시각],
                   [오류내용],
                   [저장건수],
                   [통지건수]
            FROM dbo.[수집실행] WHERE ID=@수집실행ID
            INTERSECT
            SELECT @수집실행_상태,
                   @수집실행_종료시각,
                   @수집실행_오류내용,
                   @수집실행_저장건수,
                   @수집실행_통지건수
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @수집실행ID = NULL;




        IF CASE WHEN (@수집실행_종료시각 IS NOT NULL
                AND @수집실행_상태 IN (N'중지',N'실패',N'완료')
                AND (@수집실행_상태<>N'완료'
                OR NOT EXISTS(SELECT 1
                FROM dbo.수집대조 WITH (UPDLOCK, HOLDLOCK)
                WHERE 실행=@수집실행_ID
                AND 결과 IN(N'누락',N'거부')))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 수집실행 반영
        SELECT @수집실행ID = ID
        FROM dbo.[수집실행] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @수집실행_ID;
        IF @수집실행ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태],
                   [종료시각],
                   [오류내용],
                   [저장건수],
                   [통지건수]
            FROM dbo.[수집실행] WHERE ID=@수집실행ID
            INTERSECT
            SELECT @수집실행_상태,
                   @수집실행_종료시각,
                   @수집실행_오류내용,
                   @수집실행_저장건수,
                   @수집실행_통지건수
        )
        BEGIN
            UPDATE dbo.[수집실행]
            SET [상태] = @수집실행_상태,
                [종료시각] = @수집실행_종료시각,
                [오류내용] = @수집실행_오류내용,
                [저장건수] = @수집실행_저장건수,
                [통지건수] = @수집실행_통지건수
            WHERE ID = @수집실행ID AND EXISTS (SELECT [종료시각] INTERSECT SELECT @수집실행_기대종료시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @수집실행ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-007 · 해당 범위에서 미완료 구간과 기존 완료 경계를 반환한다. 최초 조회 0건은 게시판만 직전 14일로 시작한다
CREATE OR ALTER PROCEDURE dbo.GL_P007_구간재개위치조회
    @실행주체 nvarchar(180),
    @수집구간_출처 bigint,
    @수집구간_대상종류 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수집구간_출처 IS NULL
        OR @수집구간_대상종류 IS NULL OR LEN(@수집구간_대상종류) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-007'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[출처],
               r.[대상종류],
               r.[구간키],
               r.[시작시각],
               r.[끝시각],
               r.[다음위치],
               r.[실행],
               r.[상태]
        INTO #조회범위
        FROM dbo.[수집구간] AS r
        WHERE r.[출처] = @수집구간_출처
          AND r.[대상종류] = @수집구간_대상종류;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [출처],
               [대상종류],
               [구간키],
               [시작시각],
               [끝시각],
               [다음위치],
               [실행],
               [상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-008 · 현재 실행의 출처와 구간을 대조해 처리중으로 전환한다. 완료 범위를 임의로 축소하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P008_구간배정
    @실행주체 nvarchar(180),
    @수집구간_출처 bigint,
    @수집구간_대상종류 nvarchar(80),
    @수집구간_구간키 nvarchar(80),
    @수집구간_시작시각 datetime2(3),
    @수집구간_끝시각 datetime2(3),
    @수집구간_다음위치 nvarchar(180),
    @수집구간_실행 bigint,
    @수집구간_상태 nvarchar(24),
    @수집구간_기대시작시각 datetime2(3),
    @수집구간_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @수집구간ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @수집구간ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수집구간_출처 IS NULL
        OR @수집구간_대상종류 IS NULL OR LEN(@수집구간_대상종류) = 0
        OR @수집구간_구간키 IS NULL OR LEN(@수집구간_구간키) = 0
        OR @수집구간_실행 IS NULL
        OR @수집구간_상태 IS NULL OR LEN(@수집구간_상태) = 0
        OR @수집구간_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-008'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @수집구간ID = ID
        FROM dbo.[수집구간] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @수집구간_출처 AND [대상종류] = @수집구간_대상종류 AND [구간키] = @수집구간_구간키;
        IF @수집구간ID IS NULL OR NOT EXISTS (
            SELECT [시작시각],
                   [끝시각],
                   [다음위치],
                   [실행],
                   [상태]
            FROM dbo.[수집구간] WHERE ID=@수집구간ID
            INTERSECT
            SELECT @수집구간_시작시각,
                   @수집구간_끝시각,
                   @수집구간_다음위치,
                   @수집구간_실행,
                   @수집구간_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @수집구간ID = NULL;




        IF CASE WHEN (@수집구간_상태=N'처리중'
                AND EXISTS(SELECT 1
                FROM dbo.수집실행 e WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.수집배정 a WITH (UPDLOCK, HOLDLOCK) ON a.ID=e.배정
                WHERE e.ID=@수집구간_실행
                AND a.출처=@수집구간_출처)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 수집구간 반영
        SELECT @수집구간ID = ID
        FROM dbo.[수집구간] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @수집구간_출처 AND [대상종류] = @수집구간_대상종류 AND [구간키] = @수집구간_구간키;
        IF @수집구간ID IS NULL
        BEGIN
            IF @수집구간_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[수집구간] (
                [출처],
                [대상종류],
                [구간키],
                [시작시각],
                [끝시각],
                [다음위치],
                [실행],
                [상태]
            )
            VALUES (
                @수집구간_출처,
                @수집구간_대상종류,
                @수집구간_구간키,
                @수집구간_시작시각,
                @수집구간_끝시각,
                @수집구간_다음위치,
                @수집구간_실행,
                @수집구간_상태
            );
            SET @수집구간ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [시작시각],
                   [끝시각],
                   [다음위치],
                   [실행],
                   [상태]
            FROM dbo.[수집구간] WHERE ID=@수집구간ID
            INTERSECT
            SELECT @수집구간_시작시각,
                   @수집구간_끝시각,
                   @수집구간_다음위치,
                   @수집구간_실행,
                   @수집구간_상태
        )
        BEGIN
            IF @수집구간_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[수집구간]
            SET [시작시각] = @수집구간_시작시각,
                [끝시각] = @수집구간_끝시각,
                [다음위치] = @수집구간_다음위치,
                [실행] = @수집구간_실행,
                [상태] = @수집구간_상태
            WHERE ID = @수집구간ID AND EXISTS (SELECT [시작시각] INTERSECT SELECT @수집구간_기대시작시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @수집구간ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-009 · 실행의 출처와 원문을 맞추고 기존 판본과 비교한다. 새 관찰만 판본·대조·통지를 함께 남긴다. 접근 오류는 별도 누락기록으로 보내며 카페 회원 가입은 제외한다
CREATE OR ALTER PROCEDURE dbo.GL_P009_원문관찰반영
    @실행주체 nvarchar(180),
    @구간ID bigint,
    @원문_출처 bigint,
    @원문_자료유형 nvarchar(80),
    @원문_외부키 nvarchar(180),
    @원문_상위원문 bigint,
    @원문_원본주소 nvarchar(2048),
    @원문_상태 nvarchar(24),
    @원문_최초시각 datetime2(3),
    @원문_기대상위원문 bigint,
    @원문_신규 bit,
    @원문판본_판번호 int,
    @원문판본_관찰키 nvarchar(180),
    @원문판본_실행 bigint,
    @원문판본_작성시각 datetime2(3),
    @원문판본_수집시각 datetime2(3),
    @원문판본_제목 nvarchar(500),
    @원문판본_본문 nvarchar(max),
    @원문판본_작성자표시 nvarchar(160),
    @원문판본_댓글수 int,
    @원문판본_추천수 int,
    @원문판본_삭제여부 bit,
    @수집대조_실행 bigint,
    @수집대조_대상키 nvarchar(180),
    @수집대조_결과 nvarchar(24),
    @수집대조_사유 nvarchar(max),
    @수집대조_확인시각 datetime2(3),
    @통지대기_사건키 uniqueidentifier,
    @통지대기_발신모듈 nvarchar(80),
    @통지대기_종류 nvarchar(80),
    @통지대기_대상참조 nvarchar(180),
    @통지대기_발생시각 datetime2(3),
    @통지대기_만료시각 datetime2(3),
    @통지대기_순번 int,
    @통지대기_상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @원문ID bigint OUTPUT,
    @원문판본ID bigint OUTPUT,
    @수집대조ID bigint OUTPUT,
    @통지대기ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @원문ID = NULL;
    SET @원문판본ID = NULL;
    SET @수집대조ID = NULL;
    SET @통지대기ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @구간ID IS NULL
        OR @원문_출처 IS NULL
        OR @원문_자료유형 IS NULL OR LEN(@원문_자료유형) = 0
        OR @원문_외부키 IS NULL OR LEN(@원문_외부키) = 0
        OR @원문_상태 IS NULL OR LEN(@원문_상태) = 0
        OR @원문_최초시각 IS NULL
        OR @원문_신규 IS NULL
        OR @원문판본_판번호 IS NULL
        OR @원문판본_관찰키 IS NULL OR LEN(@원문판본_관찰키) = 0
        OR @원문판본_실행 IS NULL
        OR @원문판본_수집시각 IS NULL
        OR @원문판본_삭제여부 IS NULL
        OR @수집대조_실행 IS NULL
        OR @수집대조_대상키 IS NULL OR LEN(@수집대조_대상키) = 0
        OR @수집대조_결과 IS NULL OR LEN(@수집대조_결과) = 0
        OR @수집대조_확인시각 IS NULL
        OR @통지대기_사건키 IS NULL
        OR @통지대기_발신모듈 IS NULL OR LEN(@통지대기_발신모듈) = 0
        OR @통지대기_종류 IS NULL OR LEN(@통지대기_종류) = 0
        OR @통지대기_대상참조 IS NULL OR LEN(@통지대기_대상참조) = 0
        OR @통지대기_발생시각 IS NULL
        OR @통지대기_순번 IS NULL
        OR @통지대기_상태 IS NULL OR LEN(@통지대기_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-009'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        IF CASE WHEN (@원문판본_실행=@수집대조_실행
                AND EXISTS(SELECT 1
                FROM dbo.수집구간 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@구간ID
                AND 실행=@원문판본_실행
                AND 출처=@원문_출처
                AND 상태=N'처리중')
                AND (@원문_상위원문 IS NULL
                OR EXISTS(SELECT 1
                FROM dbo.원문 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@원문_상위원문
                AND 출처=@원문_출처))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 원문 반영
        SELECT @원문ID = ID
        FROM dbo.[원문] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @원문_출처 AND [자료유형] = @원문_자료유형 AND [외부키] = @원문_외부키;
        IF @원문ID IS NULL
        BEGIN
            IF @원문_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[원문] (
                [출처],
                [자료유형],
                [외부키],
                [상위원문],
                [원본주소],
                [상태],
                [최초시각]
            )
            VALUES (
                @원문_출처,
                @원문_자료유형,
                @원문_외부키,
                @원문_상위원문,
                @원문_원본주소,
                @원문_상태,
                @원문_최초시각
            );
            SET @원문ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [상위원문],
                   [원본주소],
                   [상태]
            FROM dbo.[원문] WHERE ID=@원문ID
            INTERSECT
            SELECT @원문_상위원문,
                   @원문_원본주소,
                   @원문_상태
        )
        BEGIN
            IF @원문_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[원문]
            SET [상위원문] = @원문_상위원문,
                [원본주소] = @원문_원본주소,
                [상태] = @원문_상태
            WHERE ID = @원문ID AND EXISTS (SELECT [상위원문] INTERSECT SELECT @원문_기대상위원문);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 같은 관찰은 기존 판본으로 복귀하고 내용이 불변이면 대조만 기록한다.
        SELECT TOP (1) @원문판본ID = ID
        FROM dbo.원문판본 WITH (UPDLOCK,HOLDLOCK)
        WHERE 원문=@원문ID
        ORDER BY 판번호 DESC;

        IF EXISTS (SELECT 1 FROM dbo.원문판본 WHERE 원문=@원문ID AND 관찰키=@원문판본_관찰키 AND 판번호<>@원문판본_판번호)
            THROW 51021, N'관찰키와 판번호 불일치', 1;

        IF @원문판본ID IS NOT NULL AND @변경=0
           AND NOT EXISTS (SELECT 1 FROM dbo.원문판본 WHERE 원문=@원문ID AND 관찰키=@원문판본_관찰키)
           AND EXISTS (
               SELECT 제목, 본문, 작성시각, 작성자표시, 댓글수, 추천수, 삭제여부
               FROM dbo.원문판본 WHERE ID=@원문판본ID
               INTERSECT
               SELECT @원문판본_제목, @원문판본_본문, @원문판본_작성시각,
                      @원문판본_작성자표시, @원문판본_댓글수, @원문판본_추천수, @원문판본_삭제여부)
        BEGIN
            SET @수집대조_결과=N'변경없음';
        END
        ELSE
        BEGIN
            IF @수집대조_결과<>N'저장' OR @통지대기_상태<>N'대기'
                THROW 51021, N'저장 및 통지 상태 불일치', 1;
            IF NOT EXISTS (SELECT 1 FROM dbo.원문판본 WHERE 원문=@원문ID AND 관찰키=@원문판본_관찰키)
               AND @원문판본_판번호<>(SELECT ISNULL(MAX(판번호),0)+1 FROM dbo.원문판본 WHERE 원문=@원문ID)
                THROW 51021, N'판본 순서 불일치', 1;
            SET @원문판본ID=NULL;
            -- 원문판본 반영
            SELECT @원문판본ID = ID
            FROM dbo.[원문판본] WITH (UPDLOCK, HOLDLOCK)
            WHERE [원문] = @원문ID AND [판번호] = @원문판본_판번호;
            IF @원문판본ID IS NULL
            BEGIN
                INSERT INTO dbo.[원문판본] (
                    [원문],
                    [판번호],
                    [관찰키],
                    [실행],
                    [작성시각],
                    [수집시각],
                    [제목],
                    [본문],
                    [작성자표시],
                    [댓글수],
                    [추천수],
                    [삭제여부]
                )
                VALUES (
                    @원문ID,
                    @원문판본_판번호,
                    @원문판본_관찰키,
                    @원문판본_실행,
                    @원문판본_작성시각,
                    @원문판본_수집시각,
                    @원문판본_제목,
                    @원문판본_본문,
                    @원문판본_작성자표시,
                    @원문판본_댓글수,
                    @원문판본_추천수,
                    @원문판본_삭제여부
                );
                SET @원문판본ID = CONVERT(bigint,SCOPE_IDENTITY());
                SET @변경 = 1;
            END
            ELSE IF NOT EXISTS (
                SELECT [원문],
                       [판번호],
                       [관찰키],
                       [실행],
                       [작성시각],
                       [수집시각],
                       [제목],
                       [본문],
                       [작성자표시],
                       [댓글수],
                       [추천수],
                       [삭제여부]
                FROM dbo.[원문판본] WHERE ID=@원문판본ID
                INTERSECT
                SELECT @원문ID,
                       @원문판본_판번호,
                       @원문판본_관찰키,
                       @원문판본_실행,
                       @원문판본_작성시각,
                       @원문판본_수집시각,
                       @원문판본_제목,
                       @원문판본_본문,
                       @원문판본_작성자표시,
                       @원문판본_댓글수,
                       @원문판본_추천수,
                       @원문판본_삭제여부
            )
            BEGIN
                THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
            END;
        END;




        -- 수집대조 반영
        SELECT @수집대조ID = ID
        FROM dbo.[수집대조] WITH (UPDLOCK, HOLDLOCK)
        WHERE [실행] = @수집대조_실행 AND [대상키] = @수집대조_대상키;
        IF @수집대조ID IS NULL
        BEGIN
            INSERT INTO dbo.[수집대조] ([실행], [대상키], [판본], [결과], [사유], [확인시각])
            VALUES (
                @수집대조_실행,
                @수집대조_대상키,
                @원문판본ID,
                @수집대조_결과,
                @수집대조_사유,
                @수집대조_확인시각
            );
            SET @수집대조ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [실행],
                   [대상키],
                   [판본],
                   [결과],
                   [사유],
                   [확인시각]
            FROM dbo.[수집대조] WHERE ID=@수집대조ID
            INTERSECT
            SELECT @수집대조_실행,
                   @수집대조_대상키,
                   @원문판본ID,
                   @수집대조_결과,
                   @수집대조_사유,
                   @수집대조_확인시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        IF @수집대조_결과=N'저장'
        BEGIN
            -- 통지대기 반영
            SELECT @통지대기ID = ID
            FROM dbo.[통지대기] WITH (UPDLOCK, HOLDLOCK)
            WHERE [사건키] = @통지대기_사건키;
            IF @통지대기ID IS NOT NULL AND @변경=1
                THROW 51021, N'기존 사건키로 새 관찰을 통지할 수 없습니다.', 1;
            IF @통지대기ID IS NULL
            BEGIN
                INSERT INTO dbo.[통지대기] (
                    [사건키],
                    [발신모듈],
                    [종류],
                    [대상참조],
                    [발생시각],
                    [만료시각],
                    [순번],
                    [상태]
                )
                VALUES (
                    @통지대기_사건키,
                    @통지대기_발신모듈,
                    @통지대기_종류,
                    @통지대기_대상참조,
                    @통지대기_발생시각,
                    @통지대기_만료시각,
                    @통지대기_순번,
                    @통지대기_상태
                );
                SET @통지대기ID = CONVERT(bigint,SCOPE_IDENTITY());
                SET @변경 = 1;
            END
            ELSE IF NOT EXISTS (
                SELECT [사건키],
                       [발신모듈],
                       [종류],
                       [대상참조],
                       [발생시각],
                       [만료시각],
                       [순번],
                       [상태]
                FROM dbo.[통지대기] WHERE ID=@통지대기ID
                INTERSECT
                SELECT @통지대기_사건키,
                       @통지대기_발신모듈,
                       @통지대기_종류,
                       @통지대기_대상참조,
                       @통지대기_발생시각,
                       @통지대기_만료시각,
                       @통지대기_순번,
                       @통지대기_상태
            )
            BEGIN
                THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
            END;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @원문ID = NULL;
        SET @원문판본ID = NULL;
        SET @수집대조ID = NULL;
        SET @통지대기ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-010 · 구간의 실행과 대조 실행이 같아야 한다. 누락 또는 거부 사유를 기록하고 완료 경계를 전진시키지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P010_누락기록
    @실행주체 nvarchar(180),
    @수집대조_실행 bigint,
    @수집대조_대상키 nvarchar(180),
    @수집대조_판본 bigint,
    @수집대조_결과 nvarchar(24),
    @수집대조_사유 nvarchar(max),
    @수집대조_확인시각 datetime2(3),
    @수집구간_ID bigint,
    @수집구간_상태 nvarchar(24),
    @수집구간_기대상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @수집대조ID bigint OUTPUT,
    @수집구간ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @수집대조ID = NULL;
    SET @수집구간ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수집대조_실행 IS NULL
        OR @수집대조_대상키 IS NULL OR LEN(@수집대조_대상키) = 0
        OR @수집대조_결과 IS NULL OR LEN(@수집대조_결과) = 0
        OR @수집대조_확인시각 IS NULL
        OR @수집구간_ID IS NULL
        OR @수집구간_상태 IS NULL OR LEN(@수집구간_상태) = 0
        OR @수집구간_기대상태 IS NULL OR LEN(@수집구간_기대상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-010'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @수집대조ID = ID
        FROM dbo.[수집대조] WITH (UPDLOCK, HOLDLOCK)
        WHERE [실행] = @수집대조_실행 AND [대상키] = @수집대조_대상키;
        IF @수집대조ID IS NULL OR NOT EXISTS (
            SELECT [실행],
                   [대상키],
                   [판본],
                   [결과],
                   [사유],
                   [확인시각]
            FROM dbo.[수집대조] WHERE ID=@수집대조ID
            INTERSECT
            SELECT @수집대조_실행,
                   @수집대조_대상키,
                   @수집대조_판본,
                   @수집대조_결과,
                   @수집대조_사유,
                   @수집대조_확인시각
        ) SET @일치 = 0;
        SELECT @수집구간ID = ID
        FROM dbo.[수집구간] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @수집구간_ID;
        IF @수집구간ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[수집구간] WHERE ID=@수집구간ID
            INTERSECT
            SELECT @수집구간_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @수집대조ID = NULL;
        SET @수집구간ID = NULL;




        IF CASE WHEN (@수집구간_상태=N'누락'
                AND @수집대조_결과 IN(N'누락',N'거부')
                AND @수집대조_사유 IS NOT NULL
                AND EXISTS(SELECT 1
                FROM dbo.수집구간 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@수집구간_ID
                AND 실행=@수집대조_실행)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 수집대조 반영
        SELECT @수집대조ID = ID
        FROM dbo.[수집대조] WITH (UPDLOCK, HOLDLOCK)
        WHERE [실행] = @수집대조_실행 AND [대상키] = @수집대조_대상키;
        IF @수집대조ID IS NULL
        BEGIN
            INSERT INTO dbo.[수집대조] ([실행], [대상키], [판본], [결과], [사유], [확인시각])
            VALUES (
                @수집대조_실행,
                @수집대조_대상키,
                @수집대조_판본,
                @수집대조_결과,
                @수집대조_사유,
                @수집대조_확인시각
            );
            SET @수집대조ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [실행],
                   [대상키],
                   [판본],
                   [결과],
                   [사유],
                   [확인시각]
            FROM dbo.[수집대조] WHERE ID=@수집대조ID
            INTERSECT
            SELECT @수집대조_실행,
                   @수집대조_대상키,
                   @수집대조_판본,
                   @수집대조_결과,
                   @수집대조_사유,
                   @수집대조_확인시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 수집구간 반영
        SELECT @수집구간ID = ID
        FROM dbo.[수집구간] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @수집구간_ID;
        IF @수집구간ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[수집구간] WHERE ID=@수집구간ID
            INTERSECT
            SELECT @수집구간_상태
        )
        BEGIN
            UPDATE dbo.[수집구간]
            SET [상태] = @수집구간_상태
            WHERE ID = @수집구간ID AND EXISTS (SELECT [상태] INTERSECT SELECT @수집구간_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @수집대조ID = NULL;
        SET @수집구간ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-011 · 현재 구간의 실행에서 누락·거부가 없는 경우에만 다음 위치를 확정한다. 마지막 페이지에서만 완료를 허용한다
CREATE OR ALTER PROCEDURE dbo.GL_P011_저장경계확정
    @실행주체 nvarchar(180),
    @수집구간_ID bigint,
    @수집구간_다음위치 nvarchar(180),
    @수집구간_상태 nvarchar(24),
    @수집구간_기대다음위치 nvarchar(180),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @수집구간ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @수집구간ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수집구간_ID IS NULL
        OR @수집구간_상태 IS NULL OR LEN(@수집구간_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-011'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @수집구간ID = ID
        FROM dbo.[수집구간] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @수집구간_ID;
        IF @수집구간ID IS NULL OR NOT EXISTS (
            SELECT [다음위치],
                   [상태]
            FROM dbo.[수집구간] WHERE ID=@수집구간ID
            INTERSECT
            SELECT @수집구간_다음위치,
                   @수집구간_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @수집구간ID = NULL;




        IF CASE WHEN (EXISTS (SELECT 1
                FROM dbo.수집구간 g WITH (UPDLOCK, HOLDLOCK)
                WHERE g.ID=@수집구간_ID
                AND g.상태=N'처리중'
                AND NOT EXISTS (SELECT 1
                FROM dbo.수집대조 d WITH (UPDLOCK, HOLDLOCK)
                WHERE d.실행=g.실행
                AND d.결과 IN (N'누락',N'거부')))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 수집구간 반영
        SELECT @수집구간ID = ID
        FROM dbo.[수집구간] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @수집구간_ID;
        IF @수집구간ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [다음위치],
                   [상태]
            FROM dbo.[수집구간] WHERE ID=@수집구간ID
            INTERSECT
            SELECT @수집구간_다음위치,
                   @수집구간_상태
        )
        BEGIN
            UPDATE dbo.[수집구간]
            SET [다음위치] = @수집구간_다음위치,
                [상태] = @수집구간_상태
            WHERE ID = @수집구간ID AND EXISTS (SELECT [다음위치] INTERSECT SELECT @수집구간_기대다음위치);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @수집구간ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-012 · 출처별 원본 키로 기존 ID와 상태를 찾는다. 삭제 확인과 재확인 상태를 구분한다
CREATE OR ALTER PROCEDURE dbo.GL_P012_원문식별조회
    @실행주체 nvarchar(180),
    @원문_출처 bigint,
    @원문_자료유형 nvarchar(80),
    @원문_외부키 nvarchar(180),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @원문_출처 IS NULL
        OR @원문_자료유형 IS NULL OR LEN(@원문_자료유형) = 0
        OR @원문_외부키 IS NULL OR LEN(@원문_외부키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-012'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[출처],
               r.[자료유형],
               r.[외부키],
               r.[상위원문],
               r.[원본주소],
               r.[상태],
               r.[최초시각]
        INTO #조회범위
        FROM dbo.[원문] AS r
        WHERE r.[출처] = @원문_출처
          AND r.[자료유형] = @원문_자료유형
          AND r.[외부키] = @원문_외부키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [출처],
               [자료유형],
               [외부키],
               [상위원문],
               [원본주소],
               [상태],
               [최초시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-013 · 같은 원문에 연결한 판본만 조회한다. 재처리 시 관찰키 우선 대조 후 최신 판번호를 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P013_원문판본대조
    @실행주체 nvarchar(180),
    @원문판본_원문 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @원문판본_원문 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-013'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[원문],
               r.[판번호],
               r.[관찰키],
               r.[실행],
               r.[작성시각],
               r.[수집시각],
               r.[제목],
               r.[본문],
               r.[작성자표시],
               r.[댓글수],
               r.[추천수],
               r.[삭제여부]
        INTO #조회범위
        FROM dbo.[원문판본] AS r
        WHERE r.[원문] = @원문판본_원문;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [원문],
               [판번호],
               [관찰키],
               [실행],
               [작성시각],
               [수집시각],
               [제목],
               [본문],
               [작성자표시],
               [댓글수],
               [추천수],
               [삭제여부]
        FROM #조회범위
        ORDER BY 판번호 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-014 · 시험 실행별 저장·중복·누락과 사유를 반환해 개발자가 표본과 비교한다
CREATE OR ALTER PROCEDURE dbo.GL_P014_실행대조조회
    @실행주체 nvarchar(180),
    @수집대조_실행 bigint,
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수집대조_실행 IS NULL
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-014'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[실행],
               r.[대상키],
               r.[판본],
               r.[결과],
               r.[사유],
               r.[확인시각]
        INTO #조회범위
        FROM dbo.[수집대조] AS r
        WHERE r.[실행] = @수집대조_실행
          AND r.[확인시각] >= @시작
          AND r.[확인시각] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [실행],
               [대상키],
               [판본],
               [결과],
               [사유],
               [확인시각]
        FROM #조회범위
        ORDER BY 확인시각 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-015 · 배정별 실행 이력에서 시작·마감과 통지 결과를 분리한다
CREATE OR ALTER PROCEDURE dbo.GL_P015_실행상태조회
    @실행주체 nvarchar(180),
    @수집실행_배정 bigint,
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수집실행_배정 IS NULL
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-015'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[배정],
               r.[실행키],
               r.[이전실행],
               r.[시작시각],
               r.[종료시각],
               r.[상태],
               r.[오류내용],
               r.[저장건수],
               r.[통지건수]
        INTO #조회범위
        FROM dbo.[수집실행] AS r
        WHERE r.[배정] = @수집실행_배정
          AND r.[시작시각] >= @시작
          AND r.[시작시각] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [배정],
               [실행키],
               [이전실행],
               [시작시각],
               [종료시각],
               [상태],
               [오류내용],
               [저장건수],
               [통지건수]
        FROM #조회범위
        ORDER BY 시작시각 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-016 · 뉴스 판본의 키워드와 선정 근거를 고정한다. 이전 정정본을 덮어쓰지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P016_기사선별기록
    @실행주체 nvarchar(180),
    @기사선별_판본 bigint,
    @기사선별_키워드 nvarchar(80),
    @기사선별_판단근거 nvarchar(max),
    @기사선별_판단시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @기사선별ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @기사선별ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @기사선별_판본 IS NULL
        OR @기사선별_키워드 IS NULL OR LEN(@기사선별_키워드) = 0
        OR @기사선별_판단근거 IS NULL OR LEN(@기사선별_판단근거) = 0
        OR @기사선별_판단시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-016'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @기사선별ID = ID
        FROM dbo.[기사선별] WITH (UPDLOCK, HOLDLOCK)
        WHERE [판본] = @기사선별_판본 AND [키워드] = @기사선별_키워드 AND [판단시각] = @기사선별_판단시각;
        IF @기사선별ID IS NULL OR NOT EXISTS (
            SELECT [판본],
                   [키워드],
                   [판단근거],
                   [판단시각]
            FROM dbo.[기사선별] WHERE ID=@기사선별ID
            INTERSECT
            SELECT @기사선별_판본,
                   @기사선별_키워드,
                   @기사선별_판단근거,
                   @기사선별_판단시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @기사선별ID = NULL;




        -- 기사선별 반영
        SELECT @기사선별ID = ID
        FROM dbo.[기사선별] WITH (UPDLOCK, HOLDLOCK)
        WHERE [판본] = @기사선별_판본 AND [키워드] = @기사선별_키워드 AND [판단시각] = @기사선별_판단시각;
        IF @기사선별ID IS NULL
        BEGIN
            INSERT INTO dbo.[기사선별] ([판본], [키워드], [판단근거], [판단시각])
            VALUES (@기사선별_판본, @기사선별_키워드, @기사선별_판단근거, @기사선별_판단시각);
            SET @기사선별ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [판본],
                   [키워드],
                   [판단근거],
                   [판단시각]
            FROM dbo.[기사선별] WHERE ID=@기사선별ID
            INTERSECT
            SELECT @기사선별_판본,
                   @기사선별_키워드,
                   @기사선별_판단근거,
                   @기사선별_판단시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @기사선별ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-017 · 원문의 최신 판본이며 삭제되지 않은 기사 후보만 선별한다
CREATE OR ALTER PROCEDURE dbo.GL_P017_기사후보조회
    @실행주체 nvarchar(180),
    @기사선별_키워드 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @기사선별_키워드 IS NULL OR LEN(@기사선별_키워드) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-017'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[판본],
               r.[키워드],
               r.[판단근거],
               r.[판단시각]
        INTO #조회범위
        FROM dbo.[기사선별] AS r
        WHERE r.[키워드] = @기사선별_키워드
          AND (EXISTS (SELECT 1
                  FROM dbo.원문판본 v
                  JOIN dbo.원문 s ON s.ID=v.원문
                  WHERE v.ID=r.판본
                  AND s.상태=N'유효'
                  AND v.삭제여부=0
                  AND NOT EXISTS (SELECT 1
                  FROM dbo.원문판본 z
                  WHERE z.원문=v.원문
                  AND z.판번호>v.판번호)));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [판본],
               [키워드],
               [판단근거],
               [판단시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-018 · 기관별 발표키와 다음 판번호로 일정을 추가한다. 실제치는 발표 확인 시에만 받는다
CREATE OR ALTER PROCEDURE dbo.GL_P018_발표정정등록
    @실행주체 nvarchar(180),
    @지표발표_출처 bigint,
    @지표발표_발표키 nvarchar(180),
    @지표발표_판번호 int,
    @지표발표_지표명 nvarchar(160),
    @지표발표_기준기간 nvarchar(80),
    @지표발표_예정시각 datetime2(3),
    @지표발표_실제발표시각 datetime2(3),
    @지표발표_이전치 decimal(28,10),
    @지표발표_예상치 decimal(28,10),
    @지표발표_실제치 decimal(28,10),
    @지표발표_단위 nvarchar(80),
    @지표발표_상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @지표발표ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @지표발표ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @지표발표_출처 IS NULL
        OR @지표발표_발표키 IS NULL OR LEN(@지표발표_발표키) = 0
        OR @지표발표_판번호 IS NULL
        OR @지표발표_지표명 IS NULL OR LEN(@지표발표_지표명) = 0
        OR @지표발표_기준기간 IS NULL OR LEN(@지표발표_기준기간) = 0
        OR @지표발표_예정시각 IS NULL
        OR @지표발표_단위 IS NULL OR LEN(@지표발표_단위) = 0
        OR @지표발표_상태 IS NULL OR LEN(@지표발표_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-018'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @지표발표ID = ID
        FROM dbo.[지표발표] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @지표발표_출처 AND [발표키] = @지표발표_발표키 AND [판번호] = @지표발표_판번호;
        IF @지표발표ID IS NULL OR NOT EXISTS (
            SELECT [출처],
                   [발표키],
                   [판번호],
                   [지표명],
                   [기준기간],
                   [예정시각],
                   [실제발표시각],
                   [이전치],
                   [예상치],
                   [실제치],
                   [단위],
                   [상태]
            FROM dbo.[지표발표] WHERE ID=@지표발표ID
            INTERSECT
            SELECT @지표발표_출처,
                   @지표발표_발표키,
                   @지표발표_판번호,
                   @지표발표_지표명,
                   @지표발표_기준기간,
                   @지표발표_예정시각,
                   @지표발표_실제발표시각,
                   @지표발표_이전치,
                   @지표발표_예상치,
                   @지표발표_실제치,
                   @지표발표_단위,
                   @지표발표_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @지표발표ID = NULL;




        -- 지표발표 반영
        SELECT @지표발표ID = ID
        FROM dbo.[지표발표] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @지표발표_출처 AND [발표키] = @지표발표_발표키 AND [판번호] = @지표발표_판번호;
        IF @지표발표ID IS NULL
        BEGIN
            INSERT INTO dbo.[지표발표] (
                [출처],
                [발표키],
                [판번호],
                [지표명],
                [기준기간],
                [예정시각],
                [실제발표시각],
                [이전치],
                [예상치],
                [실제치],
                [단위],
                [상태]
            )
            VALUES (
                @지표발표_출처,
                @지표발표_발표키,
                @지표발표_판번호,
                @지표발표_지표명,
                @지표발표_기준기간,
                @지표발표_예정시각,
                @지표발표_실제발표시각,
                @지표발표_이전치,
                @지표발표_예상치,
                @지표발표_실제치,
                @지표발표_단위,
                @지표발표_상태
            );
            SET @지표발표ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [출처],
                   [발표키],
                   [판번호],
                   [지표명],
                   [기준기간],
                   [예정시각],
                   [실제발표시각],
                   [이전치],
                   [예상치],
                   [실제치],
                   [단위],
                   [상태]
            FROM dbo.[지표발표] WHERE ID=@지표발표ID
            INTERSECT
            SELECT @지표발표_출처,
                   @지표발표_발표키,
                   @지표발표_판번호,
                   @지표발표_지표명,
                   @지표발표_기준기간,
                   @지표발표_예정시각,
                   @지표발표_실제발표시각,
                   @지표발표_이전치,
                   @지표발표_예상치,
                   @지표발표_실제치,
                   @지표발표_단위,
                   @지표발표_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @지표발표ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-019 · 발표키별 최대 판번호를 먼저 골라 변경·취소 상태도 표시한다
CREATE OR ALTER PROCEDURE dbo.GL_P019_발표일정조회
    @실행주체 nvarchar(180),
    @지표발표_출처 bigint,
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @지표발표_출처 IS NULL
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-019'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[출처],
               r.[발표키],
               r.[판번호],
               r.[지표명],
               r.[기준기간],
               r.[예정시각],
               r.[실제발표시각],
               r.[이전치],
               r.[예상치],
               r.[실제치],
               r.[단위],
               r.[상태]
        INTO #조회범위
        FROM dbo.[지표발표] AS r
        WHERE r.[출처] = @지표발표_출처
          AND r.[예정시각] >= @시작
          AND r.[예정시각] < @끝
          AND (NOT EXISTS (SELECT 1 FROM dbo.지표발표 z WHERE z.출처=r.출처 AND z.발표키=r.발표키 AND z.판번호>r.판번호));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [출처],
               [발표키],
               [판번호],
               [지표명],
               [기준기간],
               [예정시각],
               [실제발표시각],
               [이전치],
               [예상치],
               [실제치],
               [단위],
               [상태]
        FROM #조회범위
        ORDER BY 예정시각 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-020 · 시장 현지 거래일별 개정판을 보존하고 휴장 시 시각을 비운다
CREATE OR ALTER PROCEDURE dbo.GL_P020_거래일정등록
    @실행주체 nvarchar(180),
    @거래일정_출처 bigint,
    @거래일정_시장 nvarchar(80),
    @거래일정_거래일 date,
    @거래일정_판번호 int,
    @거래일정_시간대 nvarchar(80),
    @거래일정_장구분 nvarchar(24),
    @거래일정_개장시각 datetime2(3),
    @거래일정_종료시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @거래일정ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @거래일정ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @거래일정_출처 IS NULL
        OR @거래일정_시장 IS NULL OR LEN(@거래일정_시장) = 0
        OR @거래일정_거래일 IS NULL
        OR @거래일정_판번호 IS NULL
        OR @거래일정_시간대 IS NULL OR LEN(@거래일정_시간대) = 0
        OR @거래일정_장구분 IS NULL OR LEN(@거래일정_장구분) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-020'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @거래일정ID = ID
        FROM dbo.[거래일정] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @거래일정_출처 AND [시장] = @거래일정_시장 AND [거래일] = @거래일정_거래일 AND [판번호] = @거래일정_판번호;
        IF @거래일정ID IS NULL OR NOT EXISTS (
            SELECT [출처],
                   [시장],
                   [거래일],
                   [판번호],
                   [시간대],
                   [장구분],
                   [개장시각],
                   [종료시각]
            FROM dbo.[거래일정] WHERE ID=@거래일정ID
            INTERSECT
            SELECT @거래일정_출처,
                   @거래일정_시장,
                   @거래일정_거래일,
                   @거래일정_판번호,
                   @거래일정_시간대,
                   @거래일정_장구분,
                   @거래일정_개장시각,
                   @거래일정_종료시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @거래일정ID = NULL;




        -- 거래일정 반영
        SELECT @거래일정ID = ID
        FROM dbo.[거래일정] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @거래일정_출처 AND [시장] = @거래일정_시장 AND [거래일] = @거래일정_거래일 AND [판번호] = @거래일정_판번호;
        IF @거래일정ID IS NULL
        BEGIN
            INSERT INTO dbo.[거래일정] (
                [출처],
                [시장],
                [거래일],
                [판번호],
                [시간대],
                [장구분],
                [개장시각],
                [종료시각]
            )
            VALUES (
                @거래일정_출처,
                @거래일정_시장,
                @거래일정_거래일,
                @거래일정_판번호,
                @거래일정_시간대,
                @거래일정_장구분,
                @거래일정_개장시각,
                @거래일정_종료시각
            );
            SET @거래일정ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [출처],
                   [시장],
                   [거래일],
                   [판번호],
                   [시간대],
                   [장구분],
                   [개장시각],
                   [종료시각]
            FROM dbo.[거래일정] WHERE ID=@거래일정ID
            INTERSECT
            SELECT @거래일정_출처,
                   @거래일정_시장,
                   @거래일정_거래일,
                   @거래일정_판번호,
                   @거래일정_시간대,
                   @거래일정_장구분,
                   @거래일정_개장시각,
                   @거래일정_종료시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @거래일정ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-021 · 허용된 출처별 최신 판본만 반환한다. 일정 부재는 정상 개장으로 해석하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P021_시장일정조회
    @실행주체 nvarchar(180),
    @거래일정_시장 nvarchar(80),
    @거래일정_거래일 date,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @거래일정_시장 IS NULL OR LEN(@거래일정_시장) = 0
        OR @거래일정_거래일 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-021'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[출처],
               r.[시장],
               r.[거래일],
               r.[판번호],
               r.[시간대],
               r.[장구분],
               r.[개장시각],
               r.[종료시각]
        INTO #조회범위
        FROM dbo.[거래일정] AS r
        WHERE r.[시장] = @거래일정_시장
          AND r.[거래일] = @거래일정_거래일
          AND (NOT EXISTS (SELECT 1
                  FROM dbo.거래일정 z
                  WHERE z.출처=r.출처
                  AND z.시장=r.시장
                  AND z.거래일=r.거래일
                  AND z.판번호>r.판번호));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [출처],
               [시장],
               [거래일],
               [판번호],
               [시간대],
               [장구분],
               [개장시각],
               [종료시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-022 · 허용 종목에 대해 전 거래일의 고저점과 실제 관측 시각을 함께 저장한다
CREATE OR ALTER PROCEDURE dbo.GL_P022_시세근거보존
    @실행주체 nvarchar(180),
    @시세근거_출처 bigint,
    @시세근거_시장 nvarchar(80),
    @시세근거_종목 nvarchar(80),
    @시세근거_관측키 nvarchar(180),
    @시세근거_거래일 date,
    @시세근거_전거래일 date,
    @시세근거_현재가 decimal(28,10),
    @시세근거_전일고점 decimal(28,10),
    @시세근거_전일저점 decimal(28,10),
    @시세근거_가격시각 datetime2(3),
    @시세근거_단위 nvarchar(80),
    @시세근거_지연여부 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @시세근거ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @시세근거ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @시세근거_출처 IS NULL
        OR @시세근거_시장 IS NULL OR LEN(@시세근거_시장) = 0
        OR @시세근거_종목 IS NULL OR LEN(@시세근거_종목) = 0
        OR @시세근거_관측키 IS NULL OR LEN(@시세근거_관측키) = 0
        OR @시세근거_거래일 IS NULL
        OR @시세근거_전거래일 IS NULL
        OR @시세근거_현재가 IS NULL
        OR @시세근거_전일고점 IS NULL
        OR @시세근거_전일저점 IS NULL
        OR @시세근거_가격시각 IS NULL
        OR @시세근거_단위 IS NULL OR LEN(@시세근거_단위) = 0
        OR @시세근거_지연여부 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-022'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @시세근거ID = ID
        FROM dbo.[시세근거] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @시세근거_출처 AND [시장] = @시세근거_시장 AND [종목] = @시세근거_종목 AND [관측키] = @시세근거_관측키;
        IF @시세근거ID IS NULL OR NOT EXISTS (
            SELECT [출처],
                   [시장],
                   [종목],
                   [관측키],
                   [거래일],
                   [전거래일],
                   [현재가],
                   [전일고점],
                   [전일저점],
                   [가격시각],
                   [단위],
                   [지연여부]
            FROM dbo.[시세근거] WHERE ID=@시세근거ID
            INTERSECT
            SELECT @시세근거_출처,
                   @시세근거_시장,
                   @시세근거_종목,
                   @시세근거_관측키,
                   @시세근거_거래일,
                   @시세근거_전거래일,
                   @시세근거_현재가,
                   @시세근거_전일고점,
                   @시세근거_전일저점,
                   @시세근거_가격시각,
                   @시세근거_단위,
                   @시세근거_지연여부
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @시세근거ID = NULL;




        -- 시세근거 반영
        SELECT @시세근거ID = ID
        FROM dbo.[시세근거] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @시세근거_출처 AND [시장] = @시세근거_시장 AND [종목] = @시세근거_종목 AND [관측키] = @시세근거_관측키;
        IF @시세근거ID IS NULL
        BEGIN
            INSERT INTO dbo.[시세근거] (
                [출처],
                [시장],
                [종목],
                [관측키],
                [거래일],
                [전거래일],
                [현재가],
                [전일고점],
                [전일저점],
                [가격시각],
                [단위],
                [지연여부]
            )
            VALUES (
                @시세근거_출처,
                @시세근거_시장,
                @시세근거_종목,
                @시세근거_관측키,
                @시세근거_거래일,
                @시세근거_전거래일,
                @시세근거_현재가,
                @시세근거_전일고점,
                @시세근거_전일저점,
                @시세근거_가격시각,
                @시세근거_단위,
                @시세근거_지연여부
            );
            SET @시세근거ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [출처],
                   [시장],
                   [종목],
                   [관측키],
                   [거래일],
                   [전거래일],
                   [현재가],
                   [전일고점],
                   [전일저점],
                   [가격시각],
                   [단위],
                   [지연여부]
            FROM dbo.[시세근거] WHERE ID=@시세근거ID
            INTERSECT
            SELECT @시세근거_출처,
                   @시세근거_시장,
                   @시세근거_종목,
                   @시세근거_관측키,
                   @시세근거_거래일,
                   @시세근거_전거래일,
                   @시세근거_현재가,
                   @시세근거_전일고점,
                   @시세근거_전일저점,
                   @시세근거_가격시각,
                   @시세근거_단위,
                   @시세근거_지연여부
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @시세근거ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-023 · 가격시각이 가장 최근인 관측을 선택한다. 지연 표시가 있으면 호출자는 감시를 중지한다
CREATE OR ALTER PROCEDURE dbo.GL_P023_종목기준조회
    @실행주체 nvarchar(180),
    @시세근거_시장 nvarchar(80),
    @시세근거_종목 nvarchar(80),
    @시세근거_거래일 date,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @시세근거_시장 IS NULL OR LEN(@시세근거_시장) = 0
        OR @시세근거_종목 IS NULL OR LEN(@시세근거_종목) = 0
        OR @시세근거_거래일 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-023'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT TOP (1) r.[ID],
               r.[출처],
               r.[시장],
               r.[종목],
               r.[관측키],
               r.[거래일],
               r.[전거래일],
               r.[현재가],
               r.[전일고점],
               r.[전일저점],
               r.[가격시각],
               r.[단위],
               r.[지연여부]
        INTO #조회범위
        FROM dbo.[시세근거] AS r
        WHERE r.[시장] = @시세근거_시장
          AND r.[종목] = @시세근거_종목
          AND r.[거래일] = @시세근거_거래일
        ORDER BY 가격시각 DESC, ID ASC;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [출처],
               [시장],
               [종목],
               [관측키],
               [거래일],
               [전거래일],
               [현재가],
               [전일고점],
               [전일저점],
               [가격시각],
               [단위],
               [지연여부]
        FROM #조회범위
        ORDER BY 가격시각 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-024 · 만료 전 대기·실패·미확인 건만 돌려준다. 전달 완료 건은 제외한다
CREATE OR ALTER PROCEDURE dbo.GL_P024_미통지조회
    @실행주체 nvarchar(180),
    @통지대기_발신모듈 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @통지대기_발신모듈 IS NULL OR LEN(@통지대기_발신모듈) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-024'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[사건키],
               r.[발신모듈],
               r.[종류],
               r.[대상참조],
               r.[발생시각],
               r.[만료시각],
               r.[순번],
               r.[상태]
        INTO #조회범위
        FROM dbo.[통지대기] AS r
        WHERE r.[발신모듈] = @통지대기_발신모듈
          AND (r.상태 IN (N'대기',N'실패',N'미확인') AND (r.만료시각 IS NULL OR r.만료시각>@지금));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [사건키],
               [발신모듈],
               [종류],
               [대상참조],
               [발생시각],
               [만료시각],
               [순번],
               [상태]
        FROM #조회범위
        ORDER BY 순번 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-025 · 전달 확인 또는 만료 근거를 대조한다. 이미 전달된 행을 대기로 되돌리지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P025_통지상태반영
    @실행주체 nvarchar(180),
    @통지대기_ID bigint,
    @통지대기_상태 nvarchar(24),
    @통지대기_기대상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @통지대기ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @통지대기ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @통지대기_ID IS NULL
        OR @통지대기_상태 IS NULL OR LEN(@통지대기_상태) = 0
        OR @통지대기_기대상태 IS NULL OR LEN(@통지대기_기대상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-025'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @통지대기ID = ID
        FROM dbo.[통지대기] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @통지대기_ID;
        IF @통지대기ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[통지대기] WHERE ID=@통지대기ID
            INTERSECT
            SELECT @통지대기_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @통지대기ID = NULL;




        IF CASE WHEN (@통지대기_기대상태<>N'전달') THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 통지대기 반영
        SELECT @통지대기ID = ID
        FROM dbo.[통지대기] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @통지대기_ID;
        IF @통지대기ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[통지대기] WHERE ID=@통지대기ID
            INTERSECT
            SELECT @통지대기_상태
        )
        BEGIN
            UPDATE dbo.[통지대기]
            SET [상태] = @통지대기_상태
            WHERE ID = @통지대기ID AND EXISTS (SELECT [상태] INTERSECT SELECT @통지대기_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @통지대기ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-026 · 수신자별 처리 결과를 기록한다. 단독 호출로 업무 변경까지 보장할 수 없어 업무 변경이 필요한 건은 해당 쓰기와 통합 전까지 보류한다
CREATE OR ALTER PROCEDURE dbo.GL_P026_수신확정
    @실행주체 nvarchar(180),
    @통지수신_통지 bigint,
    @통지수신_수신자키 nvarchar(180),
    @통지수신_결과 nvarchar(24),
    @통지수신_처리시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @통지수신ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @통지수신ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @통지수신_통지 IS NULL
        OR @통지수신_수신자키 IS NULL OR LEN(@통지수신_수신자키) = 0
        OR @통지수신_결과 IS NULL OR LEN(@통지수신_결과) = 0
        OR @통지수신_처리시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-026'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @통지수신ID = ID
        FROM dbo.[통지수신] WITH (UPDLOCK, HOLDLOCK)
        WHERE [통지] = @통지수신_통지 AND [수신자키] = @통지수신_수신자키;
        IF @통지수신ID IS NULL OR NOT EXISTS (
            SELECT [통지],
                   [수신자키],
                   [결과],
                   [처리시각]
            FROM dbo.[통지수신] WHERE ID=@통지수신ID
            INTERSECT
            SELECT @통지수신_통지,
                   @통지수신_수신자키,
                   @통지수신_결과,
                   @통지수신_처리시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @통지수신ID = NULL;




        IF CASE WHEN (@통지수신_결과 IN(N'만료',N'거부')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 통지수신 반영
        SELECT @통지수신ID = ID
        FROM dbo.[통지수신] WITH (UPDLOCK, HOLDLOCK)
        WHERE [통지] = @통지수신_통지 AND [수신자키] = @통지수신_수신자키;
        IF @통지수신ID IS NULL
        BEGIN
            INSERT INTO dbo.[통지수신] ([통지], [수신자키], [결과], [처리시각])
            VALUES (@통지수신_통지, @통지수신_수신자키, @통지수신_결과, @통지수신_처리시각);
            SET @통지수신ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [통지],
                   [수신자키],
                   [결과],
                   [처리시각]
            FROM dbo.[통지수신] WHERE ID=@통지수신ID
            INTERSECT
            SELECT @통지수신_통지,
                   @통지수신_수신자키,
                   @통지수신_결과,
                   @통지수신_처리시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @통지수신ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-027 · 원문 판본 또는 채팅 중 하나를 지정해 대기 상태로 만든다. 외부 호출은 확정 후 실행한다
CREATE OR ALTER PROCEDURE dbo.GL_P027_판정요청시작
    @실행주체 nvarchar(180),
    @판정요청_요청키 uniqueidentifier,
    @판정요청_판본 bigint,
    @판정요청_채팅 bigint,
    @판정요청_목적 nvarchar(80),
    @판정요청_요청시각 datetime2(3),
    @판정요청_응답시각 datetime2(3),
    @판정요청_판정내용 nvarchar(max),
    @판정요청_검증상태 nvarchar(24),
    @판정요청_비용 decimal(19,4),
    @판정요청_통화 nvarchar(80),
    @판정요청_사용량 int,
    @판정요청_사용단위 nvarchar(80),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @판정요청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @판정요청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @판정요청_요청키 IS NULL
        OR @판정요청_목적 IS NULL OR LEN(@판정요청_목적) = 0
        OR @판정요청_요청시각 IS NULL
        OR @판정요청_검증상태 IS NULL OR LEN(@판정요청_검증상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-027'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @판정요청ID = ID
        FROM dbo.[판정요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @판정요청_요청키;
        IF @판정요청ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [판본],
                   [채팅],
                   [목적],
                   [요청시각],
                   [응답시각],
                   [판정내용],
                   [검증상태],
                   [비용],
                   [통화],
                   [사용량],
                   [사용단위]
            FROM dbo.[판정요청] WHERE ID=@판정요청ID
            INTERSECT
            SELECT @판정요청_요청키,
                   @판정요청_판본,
                   @판정요청_채팅,
                   @판정요청_목적,
                   @판정요청_요청시각,
                   @판정요청_응답시각,
                   @판정요청_판정내용,
                   @판정요청_검증상태,
                   @판정요청_비용,
                   @판정요청_통화,
                   @판정요청_사용량,
                   @판정요청_사용단위
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @판정요청ID = NULL;




        IF CASE WHEN (@판정요청_검증상태=N'대기') THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 판정요청 반영
        SELECT @판정요청ID = ID
        FROM dbo.[판정요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @판정요청_요청키;
        IF @판정요청ID IS NULL
        BEGIN
            INSERT INTO dbo.[판정요청] (
                [요청키],
                [판본],
                [채팅],
                [목적],
                [요청시각],
                [응답시각],
                [판정내용],
                [검증상태],
                [비용],
                [통화],
                [사용량],
                [사용단위]
            )
            VALUES (
                @판정요청_요청키,
                @판정요청_판본,
                @판정요청_채팅,
                @판정요청_목적,
                @판정요청_요청시각,
                @판정요청_응답시각,
                @판정요청_판정내용,
                @판정요청_검증상태,
                @판정요청_비용,
                @판정요청_통화,
                @판정요청_사용량,
                @판정요청_사용단위
            );
            SET @판정요청ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [판본],
                   [채팅],
                   [목적],
                   [요청시각],
                   [응답시각],
                   [판정내용],
                   [검증상태],
                   [비용],
                   [통화],
                   [사용량],
                   [사용단위]
            FROM dbo.[판정요청] WHERE ID=@판정요청ID
            INTERSECT
            SELECT @판정요청_요청키,
                   @판정요청_판본,
                   @판정요청_채팅,
                   @판정요청_목적,
                   @판정요청_요청시각,
                   @판정요청_응답시각,
                   @판정요청_판정내용,
                   @판정요청_검증상태,
                   @판정요청_비용,
                   @판정요청_통화,
                   @판정요청_사용량,
                   @판정요청_사용단위
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @판정요청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-028 · 대기 중인 요청에만 검증·보류·실패를 반영한다. 미확인 비용과 0을 구별한다
CREATE OR ALTER PROCEDURE dbo.GL_P028_판정응답기록
    @실행주체 nvarchar(180),
    @판정요청_ID bigint,
    @판정요청_응답시각 datetime2(3),
    @판정요청_판정내용 nvarchar(max),
    @판정요청_검증상태 nvarchar(24),
    @판정요청_비용 decimal(19,4),
    @판정요청_통화 nvarchar(80),
    @판정요청_사용량 int,
    @판정요청_사용단위 nvarchar(80),
    @판정요청_기대응답시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @판정요청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @판정요청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @판정요청_ID IS NULL
        OR @판정요청_검증상태 IS NULL OR LEN(@판정요청_검증상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-028'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @판정요청ID = ID
        FROM dbo.[판정요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @판정요청_ID;
        IF @판정요청ID IS NULL OR NOT EXISTS (
            SELECT [응답시각],
                   [판정내용],
                   [검증상태],
                   [비용],
                   [통화],
                   [사용량],
                   [사용단위]
            FROM dbo.[판정요청] WHERE ID=@판정요청ID
            INTERSECT
            SELECT @판정요청_응답시각,
                   @판정요청_판정내용,
                   @판정요청_검증상태,
                   @판정요청_비용,
                   @판정요청_통화,
                   @판정요청_사용량,
                   @판정요청_사용단위
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @판정요청ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.판정요청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@판정요청_ID
                AND 검증상태=N'대기')
                AND @판정요청_검증상태<>N'대기'
                AND (@판정요청_비용 IS NULL
                OR @판정요청_통화 IS NOT NULL)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 판정요청 반영
        SELECT @판정요청ID = ID
        FROM dbo.[판정요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @판정요청_ID;
        IF @판정요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [응답시각],
                   [판정내용],
                   [검증상태],
                   [비용],
                   [통화],
                   [사용량],
                   [사용단위]
            FROM dbo.[판정요청] WHERE ID=@판정요청ID
            INTERSECT
            SELECT @판정요청_응답시각,
                   @판정요청_판정내용,
                   @판정요청_검증상태,
                   @판정요청_비용,
                   @판정요청_통화,
                   @판정요청_사용량,
                   @판정요청_사용단위
        )
        BEGIN
            UPDATE dbo.[판정요청]
            SET [응답시각] = @판정요청_응답시각,
                [판정내용] = @판정요청_판정내용,
                [검증상태] = @판정요청_검증상태,
                [비용] = @판정요청_비용,
                [통화] = @판정요청_통화,
                [사용량] = @판정요청_사용량,
                [사용단위] = @판정요청_사용단위
            WHERE ID = @판정요청ID AND EXISTS (SELECT [응답시각] INTERSECT SELECT @판정요청_기대응답시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @판정요청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-029 · 목적별 판정 또는 원문을 대조하고 수신 대상과 문구를 고정한다. 내용·대상 변경은 새 판번호로 등록한다
CREATE OR ALTER PROCEDURE dbo.GL_P029_문안판본등록
    @실행주체 nvarchar(180),
    @문안_문안키 uniqueidentifier,
    @문안_판번호 int,
    @문안_판정 bigint,
    @문안_문의 bigint,
    @문안_행사 bigint,
    @문안_대상종류 nvarchar(80),
    @문안_대상키 nvarchar(180),
    @문안_내용 nvarchar(max),
    @문안_작성시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @문안ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @문안ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @문안_문안키 IS NULL
        OR @문안_판번호 IS NULL
        OR @문안_대상종류 IS NULL OR LEN(@문안_대상종류) = 0
        OR @문안_대상키 IS NULL OR LEN(@문안_대상키) = 0
        OR @문안_내용 IS NULL OR LEN(@문안_내용) = 0
        OR @문안_작성시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-029'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @문안ID = ID
        FROM dbo.[문안] WITH (UPDLOCK, HOLDLOCK)
        WHERE [문안키] = @문안_문안키 AND [판번호] = @문안_판번호;
        IF @문안ID IS NULL OR NOT EXISTS (
            SELECT [문안키],
                   [판번호],
                   [판정],
                   [문의],
                   [행사],
                   [대상종류],
                   [대상키],
                   [내용],
                   [작성시각]
            FROM dbo.[문안] WHERE ID=@문안ID
            INTERSECT
            SELECT @문안_문안키,
                   @문안_판번호,
                   @문안_판정,
                   @문안_문의,
                   @문안_행사,
                   @문안_대상종류,
                   @문안_대상키,
                   @문안_내용,
                   @문안_작성시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @문안ID = NULL;




        IF CASE WHEN (@문안_판정 IS NULL
                OR EXISTS(SELECT 1
                FROM dbo.판정요청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@문안_판정
                AND 검증상태=N'검증')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 문안 반영
        SELECT @문안ID = ID
        FROM dbo.[문안] WITH (UPDLOCK, HOLDLOCK)
        WHERE [문안키] = @문안_문안키 AND [판번호] = @문안_판번호;
        IF @문안ID IS NULL
        BEGIN
            INSERT INTO dbo.[문안] (
                [문안키],
                [판번호],
                [판정],
                [문의],
                [행사],
                [대상종류],
                [대상키],
                [내용],
                [작성시각]
            )
            VALUES (
                @문안_문안키,
                @문안_판번호,
                @문안_판정,
                @문안_문의,
                @문안_행사,
                @문안_대상종류,
                @문안_대상키,
                @문안_내용,
                @문안_작성시각
            );
            SET @문안ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [문안키],
                   [판번호],
                   [판정],
                   [문의],
                   [행사],
                   [대상종류],
                   [대상키],
                   [내용],
                   [작성시각]
            FROM dbo.[문안] WHERE ID=@문안ID
            INTERSECT
            SELECT @문안_문안키,
                   @문안_판번호,
                   @문안_판정,
                   @문안_문의,
                   @문안_행사,
                   @문안_대상종류,
                   @문안_대상키,
                   @문안_내용,
                   @문안_작성시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @문안ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-030 · 승인할 대상의 문안과 근거 참조를 제공한다. 이전 판본을 최신으로 간주하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P030_문안검토조회
    @실행주체 nvarchar(180),
    @문안_대상종류 nvarchar(80),
    @문안_대상키 nvarchar(180),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @문안_대상종류 IS NULL OR LEN(@문안_대상종류) = 0
        OR @문안_대상키 IS NULL OR LEN(@문안_대상키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-030'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[문안키],
               r.[판번호],
               r.[판정],
               r.[문의],
               r.[행사],
               r.[대상종류],
               r.[대상키],
               r.[내용],
               r.[작성시각]
        INTO #조회범위
        FROM dbo.[문안] AS r
        WHERE r.[대상종류] = @문안_대상종류
          AND r.[대상키] = @문안_대상키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [문안키],
               [판번호],
               [판정],
               [문의],
               [행사],
               [대상종류],
               [대상키],
               [내용],
               [작성시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-031 · 현재 판본에만 검토 순번을 추가한다. 반려 사유와 실제 검토자를 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P031_문안검토결정
    @실행주체 nvarchar(180),
    @문안심사_문안 bigint,
    @문안심사_순번 int,
    @문안심사_검토자 bigint,
    @문안심사_결정 nvarchar(24),
    @문안심사_사유 nvarchar(max),
    @문안심사_결정시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @문안심사ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @문안심사ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @문안심사_문안 IS NULL
        OR @문안심사_순번 IS NULL
        OR @문안심사_검토자 IS NULL
        OR @문안심사_결정 IS NULL OR LEN(@문안심사_결정) = 0
        OR @문안심사_결정시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-031'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @문안심사ID = ID
        FROM dbo.[문안심사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [문안] = @문안심사_문안 AND [순번] = @문안심사_순번;
        IF @문안심사ID IS NULL OR NOT EXISTS (
            SELECT [문안],
                   [순번],
                   [검토자],
                   [결정],
                   [사유],
                   [결정시각]
            FROM dbo.[문안심사] WHERE ID=@문안심사ID
            INTERSECT
            SELECT @문안심사_문안,
                   @문안심사_순번,
                   @문안심사_검토자,
                   @문안심사_결정,
                   @문안심사_사유,
                   @문안심사_결정시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @문안심사ID = NULL;




        IF CASE WHEN ((@문안심사_결정<>N'반려'
                OR @문안심사_사유 IS NOT NULL)
                AND @문안심사_순번=1+(SELECT COALESCE(MAX(순번),0)
                FROM dbo.문안심사 WITH (UPDLOCK, HOLDLOCK)
                WHERE 문안=@문안심사_문안)
                AND EXISTS(SELECT 1
                FROM dbo.문안 v WITH (UPDLOCK, HOLDLOCK)
                WHERE v.ID=@문안심사_문안
                AND NOT EXISTS (SELECT 1
                FROM dbo.문안 z WITH (UPDLOCK, HOLDLOCK)
                WHERE z.문안키=v.문안키
                AND z.판번호>v.판번호))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 문안심사 반영
        SELECT @문안심사ID = ID
        FROM dbo.[문안심사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [문안] = @문안심사_문안 AND [순번] = @문안심사_순번;
        IF @문안심사ID IS NULL
        BEGIN
            INSERT INTO dbo.[문안심사] ([문안], [순번], [검토자], [결정], [사유], [결정시각])
            VALUES (
                @문안심사_문안,
                @문안심사_순번,
                @문안심사_검토자,
                @문안심사_결정,
                @문안심사_사유,
                @문안심사_결정시각
            );
            SET @문안심사ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [문안],
                   [순번],
                   [검토자],
                   [결정],
                   [사유],
                   [결정시각]
            FROM dbo.[문안심사] WHERE ID=@문안심사ID
            INTERSECT
            SELECT @문안심사_문안,
                   @문안심사_순번,
                   @문안심사_검토자,
                   @문안심사_결정,
                   @문안심사_사유,
                   @문안심사_결정시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @문안심사ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-032 · 현재 방송과 기사 또는 지표 판본 하나를 연결한다. 심사만 기록하고 전송은 생성하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P032_방송문안심사
    @실행주체 nvarchar(180),
    @문안심사_문안 bigint,
    @문안심사_순번 int,
    @문안심사_검토자 bigint,
    @문안심사_결정 nvarchar(24),
    @문안심사_사유 nvarchar(max),
    @문안심사_결정시각 datetime2(3),
    @송출검토_방송 bigint,
    @송출검토_지표 bigint,
    @송출검토_기사 bigint,
    @송출검토_검토시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @문안심사ID bigint OUTPUT,
    @송출검토ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @문안심사ID = NULL;
    SET @송출검토ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @문안심사_문안 IS NULL
        OR @문안심사_순번 IS NULL
        OR @문안심사_검토자 IS NULL
        OR @문안심사_결정 IS NULL OR LEN(@문안심사_결정) = 0
        OR @문안심사_결정시각 IS NULL
        OR @송출검토_방송 IS NULL
        OR @송출검토_검토시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-032'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @문안심사ID = ID
        FROM dbo.[문안심사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [문안] = @문안심사_문안 AND [순번] = @문안심사_순번;
        IF @문안심사ID IS NULL OR NOT EXISTS (
            SELECT [문안],
                   [순번],
                   [검토자],
                   [결정],
                   [사유],
                   [결정시각]
            FROM dbo.[문안심사] WHERE ID=@문안심사ID
            INTERSECT
            SELECT @문안심사_문안,
                   @문안심사_순번,
                   @문안심사_검토자,
                   @문안심사_결정,
                   @문안심사_사유,
                   @문안심사_결정시각
        ) SET @일치 = 0;
        SELECT @송출검토ID = ID
        FROM dbo.[송출검토] WITH (UPDLOCK, HOLDLOCK)
        WHERE [심사] = @문안심사ID;
        IF @송출검토ID IS NULL OR NOT EXISTS (
            SELECT [방송],
                   [지표],
                   [기사],
                   [심사],
                   [검토시각]
            FROM dbo.[송출검토] WHERE ID=@송출검토ID
            INTERSECT
            SELECT @송출검토_방송,
                   @송출검토_지표,
                   @송출검토_기사,
                   @문안심사ID,
                   @송출검토_검토시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @문안심사ID = NULL;
        SET @송출검토ID = NULL;




        IF CASE WHEN ((@문안심사_결정<>N'반려'
                OR @문안심사_사유 IS NOT NULL)
                AND @문안심사_순번=1+(SELECT COALESCE(MAX(순번),0)
                FROM dbo.문안심사 WITH (UPDLOCK, HOLDLOCK)
                WHERE 문안=@문안심사_문안)
                AND EXISTS(SELECT 1
                FROM dbo.문안 v WITH (UPDLOCK, HOLDLOCK)
                WHERE v.ID=@문안심사_문안
                AND NOT EXISTS (SELECT 1
                FROM dbo.문안 z WITH (UPDLOCK, HOLDLOCK)
                WHERE z.문안키=v.문안키
                AND z.판번호>v.판번호))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.방송 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@송출검토_방송
                AND 상태=N'진행')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 문안심사 반영
        SELECT @문안심사ID = ID
        FROM dbo.[문안심사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [문안] = @문안심사_문안 AND [순번] = @문안심사_순번;
        IF @문안심사ID IS NULL
        BEGIN
            INSERT INTO dbo.[문안심사] ([문안], [순번], [검토자], [결정], [사유], [결정시각])
            VALUES (
                @문안심사_문안,
                @문안심사_순번,
                @문안심사_검토자,
                @문안심사_결정,
                @문안심사_사유,
                @문안심사_결정시각
            );
            SET @문안심사ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [문안],
                   [순번],
                   [검토자],
                   [결정],
                   [사유],
                   [결정시각]
            FROM dbo.[문안심사] WHERE ID=@문안심사ID
            INTERSECT
            SELECT @문안심사_문안,
                   @문안심사_순번,
                   @문안심사_검토자,
                   @문안심사_결정,
                   @문안심사_사유,
                   @문안심사_결정시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 송출검토 반영
        SELECT @송출검토ID = ID
        FROM dbo.[송출검토] WITH (UPDLOCK, HOLDLOCK)
        WHERE [심사] = @문안심사ID;
        IF @송출검토ID IS NULL
        BEGIN
            INSERT INTO dbo.[송출검토] ([방송], [지표], [기사], [심사], [검토시각])
            VALUES (@송출검토_방송, @송출검토_지표, @송출검토_기사, @문안심사ID, @송출검토_검토시각);
            SET @송출검토ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [방송],
                   [지표],
                   [기사],
                   [심사],
                   [검토시각]
            FROM dbo.[송출검토] WHERE ID=@송출검토ID
            INTERSECT
            SELECT @송출검토_방송,
                   @송출검토_지표,
                   @송출검토_기사,
                   @문안심사ID,
                   @송출검토_검토시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @문안심사ID = NULL;
        SET @송출검토ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-033 · 대상별 중단 상태와 변경 사유를 함께 남긴다. 재개가 자동 발송을 뜻하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P033_발행중지변경
    @실행주체 nvarchar(180),
    @발행제어_대상종류 nvarchar(80),
    @발행제어_대상키 nvarchar(180),
    @발행제어_중지여부 bit,
    @발행제어_변경자 bigint,
    @발행제어_변경시각 datetime2(3),
    @발행제어_사유 nvarchar(max),
    @발행제어_기대중지여부 bit,
    @발행제어_신규 bit,
    @변경감사_요청키 uniqueidentifier,
    @변경감사_대상종류 nvarchar(80),
    @변경감사_대상참조 nvarchar(180),
    @변경감사_이전판본 nvarchar(180),
    @변경감사_이후판본 nvarchar(180),
    @변경감사_처리자 bigint,
    @변경감사_사유 nvarchar(max),
    @변경감사_시각 datetime2(3),
    @변경감사_결과 nvarchar(80),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @발행제어ID bigint OUTPUT,
    @변경감사ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @발행제어ID = NULL;
    SET @변경감사ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @발행제어_대상종류 IS NULL OR LEN(@발행제어_대상종류) = 0
        OR @발행제어_대상키 IS NULL OR LEN(@발행제어_대상키) = 0
        OR @발행제어_중지여부 IS NULL
        OR @발행제어_변경자 IS NULL
        OR @발행제어_변경시각 IS NULL
        OR @발행제어_사유 IS NULL OR LEN(@발행제어_사유) = 0
        OR @발행제어_신규 IS NULL
        OR @변경감사_요청키 IS NULL
        OR @변경감사_대상종류 IS NULL OR LEN(@변경감사_대상종류) = 0
        OR @변경감사_대상참조 IS NULL OR LEN(@변경감사_대상참조) = 0
        OR @변경감사_처리자 IS NULL
        OR @변경감사_사유 IS NULL OR LEN(@변경감사_사유) = 0
        OR @변경감사_시각 IS NULL
        OR @변경감사_결과 IS NULL OR LEN(@변경감사_결과) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-033'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @발행제어ID = ID
        FROM dbo.[발행제어] WITH (UPDLOCK, HOLDLOCK)
        WHERE [대상종류] = @발행제어_대상종류 AND [대상키] = @발행제어_대상키;
        IF @발행제어ID IS NULL OR NOT EXISTS (
            SELECT [중지여부],
                   [변경자],
                   [변경시각],
                   [사유]
            FROM dbo.[발행제어] WHERE ID=@발행제어ID
            INTERSECT
            SELECT @발행제어_중지여부,
                   @발행제어_변경자,
                   @발행제어_변경시각,
                   @발행제어_사유
        ) SET @일치 = 0;
        SELECT @변경감사ID = ID
        FROM dbo.[변경감사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @변경감사_요청키;
        IF @변경감사ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [대상종류],
                   [대상참조],
                   [이전판본],
                   [이후판본],
                   [처리자],
                   [사유],
                   [시각],
                   [결과]
            FROM dbo.[변경감사] WHERE ID=@변경감사ID
            INTERSECT
            SELECT @변경감사_요청키,
                   @변경감사_대상종류,
                   @변경감사_대상참조,
                   @변경감사_이전판본,
                   @변경감사_이후판본,
                   @변경감사_처리자,
                   @변경감사_사유,
                   @변경감사_시각,
                   @변경감사_결과
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @발행제어ID = NULL;
        SET @변경감사ID = NULL;




        -- 발행제어 반영
        SELECT @발행제어ID = ID
        FROM dbo.[발행제어] WITH (UPDLOCK, HOLDLOCK)
        WHERE [대상종류] = @발행제어_대상종류 AND [대상키] = @발행제어_대상키;
        IF @발행제어ID IS NULL
        BEGIN
            IF @발행제어_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[발행제어] (
                [대상종류],
                [대상키],
                [중지여부],
                [변경자],
                [변경시각],
                [사유]
            )
            VALUES (
                @발행제어_대상종류,
                @발행제어_대상키,
                @발행제어_중지여부,
                @발행제어_변경자,
                @발행제어_변경시각,
                @발행제어_사유
            );
            SET @발행제어ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [중지여부],
                   [변경자],
                   [변경시각],
                   [사유]
            FROM dbo.[발행제어] WHERE ID=@발행제어ID
            INTERSECT
            SELECT @발행제어_중지여부,
                   @발행제어_변경자,
                   @발행제어_변경시각,
                   @발행제어_사유
        )
        BEGIN
            IF @발행제어_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[발행제어]
            SET [중지여부] = @발행제어_중지여부,
                [변경자] = @발행제어_변경자,
                [변경시각] = @발행제어_변경시각,
                [사유] = @발행제어_사유
            WHERE ID = @발행제어ID AND EXISTS (SELECT [중지여부] INTERSECT SELECT @발행제어_기대중지여부);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 변경감사 반영
        SELECT @변경감사ID = ID
        FROM dbo.[변경감사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @변경감사_요청키;
        IF @변경감사ID IS NULL
        BEGIN
            INSERT INTO dbo.[변경감사] (
                [요청키],
                [대상종류],
                [대상참조],
                [이전판본],
                [이후판본],
                [처리자],
                [사유],
                [시각],
                [결과]
            )
            VALUES (
                @변경감사_요청키,
                @변경감사_대상종류,
                @변경감사_대상참조,
                @변경감사_이전판본,
                @변경감사_이후판본,
                @변경감사_처리자,
                @변경감사_사유,
                @변경감사_시각,
                @변경감사_결과
            );
            SET @변경감사ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [대상종류],
                   [대상참조],
                   [이전판본],
                   [이후판본],
                   [처리자],
                   [사유],
                   [시각],
                   [결과]
            FROM dbo.[변경감사] WHERE ID=@변경감사ID
            INTERSECT
            SELECT @변경감사_요청키,
                   @변경감사_대상종류,
                   @변경감사_대상참조,
                   @변경감사_이전판본,
                   @변경감사_이후판본,
                   @변경감사_처리자,
                   @변경감사_사유,
                   @변경감사_시각,
                   @변경감사_결과
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @발행제어ID = NULL;
        SET @변경감사ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-034 · 같은 대상·유형·원인 전송 중복을 막고 최신 승인·방송 지속·중단 상태를 확인한다. 최초 전송중 행과 시도 시작을 함께 기록한다. 속보는 직접 조작만 허용한다
CREATE OR ALTER PROCEDURE dbo.GL_P034_전송시작
    @실행주체 nvarchar(180),
    @수동조작 bit,
    @전송_전송키 uniqueidentifier,
    @전송_문안 bigint,
    @전송_심사 bigint,
    @전송_방송 bigint,
    @전송_대상키 nvarchar(180),
    @전송_유형 nvarchar(80),
    @전송_원인참조 nvarchar(80),
    @전송_발생시각 datetime2(3),
    @전송_만료시각 datetime2(3),
    @전송_상태 nvarchar(24),
    @전송시도_시도번호 int,
    @전송시도_관측번호 int,
    @전송시도_관측시각 datetime2(3),
    @전송시도_결과 nvarchar(24),
    @전송시도_외부결과키 nvarchar(180),
    @전송시도_사유 nvarchar(max),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @전송ID bigint OUTPUT,
    @전송시도ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @전송ID = NULL;
    SET @전송시도ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수동조작 IS NULL
        OR @전송_전송키 IS NULL
        OR @전송_대상키 IS NULL OR LEN(@전송_대상키) = 0
        OR @전송_유형 IS NULL OR LEN(@전송_유형) = 0
        OR @전송_원인참조 IS NULL OR LEN(@전송_원인참조) = 0
        OR @전송_발생시각 IS NULL
        OR @전송_상태 IS NULL OR LEN(@전송_상태) = 0
        OR @전송시도_시도번호 IS NULL
        OR @전송시도_관측번호 IS NULL
        OR @전송시도_관측시각 IS NULL
        OR @전송시도_결과 IS NULL OR LEN(@전송시도_결과) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-034'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @전송ID = ID
        FROM dbo.[전송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [전송키] = @전송_전송키;
        IF @전송ID IS NULL OR NOT EXISTS (
            SELECT [전송키],
                   [문안],
                   [심사],
                   [방송],
                   [대상키],
                   [유형],
                   [원인참조],
                   [발생시각],
                   [만료시각],
                   [상태]
            FROM dbo.[전송] WHERE ID=@전송ID
            INTERSECT
            SELECT @전송_전송키,
                   @전송_문안,
                   @전송_심사,
                   @전송_방송,
                   @전송_대상키,
                   @전송_유형,
                   @전송_원인참조,
                   @전송_발생시각,
                   @전송_만료시각,
                   @전송_상태
        ) SET @일치 = 0;
        SELECT @전송시도ID = ID
        FROM dbo.[전송시도] WITH (UPDLOCK, HOLDLOCK)
        WHERE [전송] = @전송ID AND [시도번호] = @전송시도_시도번호 AND [관측번호] = @전송시도_관측번호;
        IF @전송시도ID IS NULL OR NOT EXISTS (
            SELECT [전송],
                   [시도번호],
                   [관측번호],
                   [관측시각],
                   [결과],
                   [외부결과키],
                   [사유]
            FROM dbo.[전송시도] WHERE ID=@전송시도ID
            INTERSECT
            SELECT @전송ID,
                   @전송시도_시도번호,
                   @전송시도_관측번호,
                   @전송시도_관측시각,
                   @전송시도_결과,
                   @전송시도_외부결과키,
                   @전송시도_사유
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @전송ID = NULL;
        SET @전송시도ID = NULL;




        IF CASE WHEN (@전송_상태=N'전송중'
                AND @전송시도_결과=N'시작'
                AND @전송시도_시도번호=1
                AND @전송시도_관측번호=1
                AND (@전송_만료시각 IS NULL
                OR @전송_만료시각>@지금)
                AND (@전송_방송 IS NULL
                OR EXISTS (SELECT 1
                FROM dbo.방송 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@전송_방송
                AND 상태=N'진행'))
                AND NOT EXISTS (SELECT 1
                FROM dbo.발행제어 WITH (UPDLOCK, HOLDLOCK)
                WHERE 대상키=@전송_대상키
                AND 중지여부=1)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF CASE WHEN ((@전송_유형 NOT IN (N'속보',N'긴급속보')
                OR (@수동조작=1
                AND EXISTS(SELECT 1
                FROM dbo.송출검토 WITH (UPDLOCK, HOLDLOCK)
                WHERE 방송=@전송_방송
                AND 심사=@전송_심사
                AND 기사 IS NOT NULL)))
                AND ((@전송_문안 IS NULL
                AND @전송_심사 IS NULL
                AND @전송_유형 IN (N'인사',N'후원',N'공지',N'돌파',N'당첨발표',N'휴장'))
                OR EXISTS (SELECT 1
                FROM dbo.문안심사 s WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.문안 v WITH (UPDLOCK, HOLDLOCK) ON v.ID=s.문안
                WHERE s.ID=@전송_심사
                AND s.문안=@전송_문안
                AND v.대상키=@전송_대상키
                AND s.결정=N'승인'
                AND NOT EXISTS (SELECT 1
                FROM dbo.문안심사 x WITH (UPDLOCK, HOLDLOCK)
                WHERE x.문안=v.ID
                AND x.순번>s.순번)
                AND NOT EXISTS (SELECT 1
                FROM dbo.문안 x WITH (UPDLOCK, HOLDLOCK)
                WHERE x.문안키=v.문안키
                AND x.판번호>v.판번호)))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 전송 반영
        SELECT @전송ID = ID
        FROM dbo.[전송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [전송키] = @전송_전송키;
        IF @전송ID IS NULL
        BEGIN
            INSERT INTO dbo.[전송] (
                [전송키],
                [문안],
                [심사],
                [방송],
                [대상키],
                [유형],
                [원인참조],
                [발생시각],
                [만료시각],
                [상태]
            )
            VALUES (
                @전송_전송키,
                @전송_문안,
                @전송_심사,
                @전송_방송,
                @전송_대상키,
                @전송_유형,
                @전송_원인참조,
                @전송_발생시각,
                @전송_만료시각,
                @전송_상태
            );
            SET @전송ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [전송키],
                   [문안],
                   [심사],
                   [방송],
                   [대상키],
                   [유형],
                   [원인참조],
                   [발생시각],
                   [만료시각],
                   [상태]
            FROM dbo.[전송] WHERE ID=@전송ID
            INTERSECT
            SELECT @전송_전송키,
                   @전송_문안,
                   @전송_심사,
                   @전송_방송,
                   @전송_대상키,
                   @전송_유형,
                   @전송_원인참조,
                   @전송_발생시각,
                   @전송_만료시각,
                   @전송_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 전송시도 반영
        SELECT @전송시도ID = ID
        FROM dbo.[전송시도] WITH (UPDLOCK, HOLDLOCK)
        WHERE [전송] = @전송ID AND [시도번호] = @전송시도_시도번호 AND [관측번호] = @전송시도_관측번호;
        IF @전송시도ID IS NULL
        BEGIN
            INSERT INTO dbo.[전송시도] (
                [전송],
                [시도번호],
                [관측번호],
                [관측시각],
                [결과],
                [외부결과키],
                [사유]
            )
            VALUES (
                @전송ID,
                @전송시도_시도번호,
                @전송시도_관측번호,
                @전송시도_관측시각,
                @전송시도_결과,
                @전송시도_외부결과키,
                @전송시도_사유
            );
            SET @전송시도ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [전송],
                   [시도번호],
                   [관측번호],
                   [관측시각],
                   [결과],
                   [외부결과키],
                   [사유]
            FROM dbo.[전송시도] WHERE ID=@전송시도ID
            INTERSECT
            SELECT @전송ID,
                   @전송시도_시도번호,
                   @전송시도_관측번호,
                   @전송시도_관측시각,
                   @전송시도_결과,
                   @전송시도_외부결과키,
                   @전송시도_사유
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @전송ID = NULL;
        SET @전송시도ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-035 · 기존 시도에 새 관측을 추가하고 확인된 성공·실패·미확인을 구분한다. 성공을 되돌리지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P035_전달결과대조
    @실행주체 nvarchar(180),
    @전송시도_전송 bigint,
    @전송시도_시도번호 int,
    @전송시도_관측번호 int,
    @전송시도_관측시각 datetime2(3),
    @전송시도_결과 nvarchar(24),
    @전송시도_외부결과키 nvarchar(180),
    @전송시도_사유 nvarchar(max),
    @전송_ID bigint,
    @전송_상태 nvarchar(24),
    @전송_기대상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @전송시도ID bigint OUTPUT,
    @전송ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @전송시도ID = NULL;
    SET @전송ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @전송시도_전송 IS NULL
        OR @전송시도_시도번호 IS NULL
        OR @전송시도_관측번호 IS NULL
        OR @전송시도_관측시각 IS NULL
        OR @전송시도_결과 IS NULL OR LEN(@전송시도_결과) = 0
        OR @전송_ID IS NULL
        OR @전송_상태 IS NULL OR LEN(@전송_상태) = 0
        OR @전송_기대상태 IS NULL OR LEN(@전송_기대상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-035'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @전송시도ID = ID
        FROM dbo.[전송시도] WITH (UPDLOCK, HOLDLOCK)
        WHERE [전송] = @전송시도_전송 AND [시도번호] = @전송시도_시도번호 AND [관측번호] = @전송시도_관측번호;
        IF @전송시도ID IS NULL OR NOT EXISTS (
            SELECT [전송],
                   [시도번호],
                   [관측번호],
                   [관측시각],
                   [결과],
                   [외부결과키],
                   [사유]
            FROM dbo.[전송시도] WHERE ID=@전송시도ID
            INTERSECT
            SELECT @전송시도_전송,
                   @전송시도_시도번호,
                   @전송시도_관측번호,
                   @전송시도_관측시각,
                   @전송시도_결과,
                   @전송시도_외부결과키,
                   @전송시도_사유
        ) SET @일치 = 0;
        SELECT @전송ID = ID
        FROM dbo.[전송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @전송_ID;
        IF @전송ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[전송] WHERE ID=@전송ID
            INTERSECT
            SELECT @전송_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @전송시도ID = NULL;
        SET @전송ID = NULL;




        IF CASE WHEN (@전송시도_전송=@전송_ID
                AND @전송_기대상태 IN(N'전송중',N'미확인')
                AND (@전송시도_결과=@전송_상태
                OR (@전송시도_결과=N'대조완료'
                AND @전송_상태 IN(N'성공',N'실패')))
                AND @전송시도_관측번호=(SELECT MAX(관측번호)+1
                FROM dbo.전송시도 WITH (UPDLOCK, HOLDLOCK)
                WHERE 전송=@전송_ID
                AND 시도번호=@전송시도_시도번호)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 전송시도 반영
        SELECT @전송시도ID = ID
        FROM dbo.[전송시도] WITH (UPDLOCK, HOLDLOCK)
        WHERE [전송] = @전송시도_전송 AND [시도번호] = @전송시도_시도번호 AND [관측번호] = @전송시도_관측번호;
        IF @전송시도ID IS NULL
        BEGIN
            INSERT INTO dbo.[전송시도] (
                [전송],
                [시도번호],
                [관측번호],
                [관측시각],
                [결과],
                [외부결과키],
                [사유]
            )
            VALUES (
                @전송시도_전송,
                @전송시도_시도번호,
                @전송시도_관측번호,
                @전송시도_관측시각,
                @전송시도_결과,
                @전송시도_외부결과키,
                @전송시도_사유
            );
            SET @전송시도ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [전송],
                   [시도번호],
                   [관측번호],
                   [관측시각],
                   [결과],
                   [외부결과키],
                   [사유]
            FROM dbo.[전송시도] WHERE ID=@전송시도ID
            INTERSECT
            SELECT @전송시도_전송,
                   @전송시도_시도번호,
                   @전송시도_관측번호,
                   @전송시도_관측시각,
                   @전송시도_결과,
                   @전송시도_외부결과키,
                   @전송시도_사유
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 전송 반영
        SELECT @전송ID = ID
        FROM dbo.[전송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @전송_ID;
        IF @전송ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[전송] WHERE ID=@전송ID
            INTERSECT
            SELECT @전송_상태
        )
        BEGIN
            UPDATE dbo.[전송]
            SET [상태] = @전송_상태
            WHERE ID = @전송ID AND EXISTS (SELECT [상태] INTERSECT SELECT @전송_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @전송시도ID = NULL;
        SET @전송ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-036 · 응답 단절 시 동일 전송키의 상태와 원인참조를 대조한다
CREATE OR ALTER PROCEDURE dbo.GL_P036_전송확인조회
    @실행주체 nvarchar(180),
    @전송_전송키 uniqueidentifier,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @전송_전송키 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-036'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[전송키],
               r.[문안],
               r.[심사],
               r.[방송],
               r.[대상키],
               r.[유형],
               r.[원인참조],
               r.[발생시각],
               r.[만료시각],
               r.[상태]
        INTO #조회범위
        FROM dbo.[전송] AS r
        WHERE r.[전송키] = @전송_전송키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [전송키],
               [문안],
               [심사],
               [방송],
               [대상키],
               [유형],
               [원인참조],
               [발생시각],
               [만료시각],
               [상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-037 · 미전달이 확인된 실패 건만 유효한 승인과 대조해 다음 시도를 시작한다. 미확인·만료·종료된 방송은 거절한다
CREATE OR ALTER PROCEDURE dbo.GL_P037_발송재개
    @실행주체 nvarchar(180),
    @전송_ID bigint,
    @전송_상태 nvarchar(24),
    @전송_기대상태 nvarchar(24),
    @전송시도_전송 bigint,
    @전송시도_시도번호 int,
    @전송시도_관측번호 int,
    @전송시도_관측시각 datetime2(3),
    @전송시도_결과 nvarchar(24),
    @전송시도_외부결과키 nvarchar(180),
    @전송시도_사유 nvarchar(max),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @전송ID bigint OUTPUT,
    @전송시도ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @전송ID = NULL;
    SET @전송시도ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @전송_ID IS NULL
        OR @전송_상태 IS NULL OR LEN(@전송_상태) = 0
        OR @전송_기대상태 IS NULL OR LEN(@전송_기대상태) = 0
        OR @전송시도_전송 IS NULL
        OR @전송시도_시도번호 IS NULL
        OR @전송시도_관측번호 IS NULL
        OR @전송시도_관측시각 IS NULL
        OR @전송시도_결과 IS NULL OR LEN(@전송시도_결과) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-037'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @전송ID = ID
        FROM dbo.[전송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @전송_ID;
        IF @전송ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[전송] WHERE ID=@전송ID
            INTERSECT
            SELECT @전송_상태
        ) SET @일치 = 0;
        SELECT @전송시도ID = ID
        FROM dbo.[전송시도] WITH (UPDLOCK, HOLDLOCK)
        WHERE [전송] = @전송시도_전송 AND [시도번호] = @전송시도_시도번호 AND [관측번호] = @전송시도_관측번호;
        IF @전송시도ID IS NULL OR NOT EXISTS (
            SELECT [전송],
                   [시도번호],
                   [관측번호],
                   [관측시각],
                   [결과],
                   [외부결과키],
                   [사유]
            FROM dbo.[전송시도] WHERE ID=@전송시도ID
            INTERSECT
            SELECT @전송시도_전송,
                   @전송시도_시도번호,
                   @전송시도_관측번호,
                   @전송시도_관측시각,
                   @전송시도_결과,
                   @전송시도_외부결과키,
                   @전송시도_사유
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @전송ID = NULL;
        SET @전송시도ID = NULL;




        IF CASE WHEN (@전송시도_전송=@전송_ID
                AND @전송_기대상태=N'실패'
                AND @전송_상태=N'전송중'
                AND @전송시도_결과=N'시작'
                AND @전송시도_관측번호=1
                AND @전송시도_시도번호=(SELECT MAX(시도번호)+1
                FROM dbo.전송시도 WITH (UPDLOCK, HOLDLOCK)
                WHERE 전송=@전송_ID)
                AND EXISTS(SELECT 1
                FROM dbo.전송 t WITH (UPDLOCK, HOLDLOCK)
                WHERE t.ID=@전송_ID
                AND (t.만료시각 IS NULL
                OR t.만료시각>@지금)
                AND (t.방송 IS NULL
                OR EXISTS(SELECT 1
                FROM dbo.방송 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=t.방송
                AND 상태=N'진행'))
                AND NOT EXISTS(SELECT 1
                FROM dbo.발행제어 WITH (UPDLOCK, HOLDLOCK)
                WHERE 대상키=t.대상키
                AND 중지여부=1)
                AND (t.심사 IS NULL
                OR EXISTS(SELECT 1
                FROM dbo.문안심사 s WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.문안 v WITH (UPDLOCK, HOLDLOCK) ON v.ID=s.문안
                WHERE s.ID=t.심사
                AND s.결정=N'승인'
                AND NOT EXISTS(SELECT 1
                FROM dbo.문안심사 z WITH (UPDLOCK, HOLDLOCK)
                WHERE z.문안=s.문안
                AND z.순번>s.순번)
                AND NOT EXISTS(SELECT 1
                FROM dbo.문안 z WITH (UPDLOCK, HOLDLOCK)
                WHERE z.문안키=v.문안키
                AND z.판번호>v.판번호))))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 전송 반영
        SELECT @전송ID = ID
        FROM dbo.[전송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @전송_ID;
        IF @전송ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[전송] WHERE ID=@전송ID
            INTERSECT
            SELECT @전송_상태
        )
        BEGIN
            UPDATE dbo.[전송]
            SET [상태] = @전송_상태
            WHERE ID = @전송ID AND EXISTS (SELECT [상태] INTERSECT SELECT @전송_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 전송시도 반영
        SELECT @전송시도ID = ID
        FROM dbo.[전송시도] WITH (UPDLOCK, HOLDLOCK)
        WHERE [전송] = @전송시도_전송 AND [시도번호] = @전송시도_시도번호 AND [관측번호] = @전송시도_관측번호;
        IF @전송시도ID IS NULL
        BEGIN
            INSERT INTO dbo.[전송시도] (
                [전송],
                [시도번호],
                [관측번호],
                [관측시각],
                [결과],
                [외부결과키],
                [사유]
            )
            VALUES (
                @전송시도_전송,
                @전송시도_시도번호,
                @전송시도_관측번호,
                @전송시도_관측시각,
                @전송시도_결과,
                @전송시도_외부결과키,
                @전송시도_사유
            );
            SET @전송시도ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [전송],
                   [시도번호],
                   [관측번호],
                   [관측시각],
                   [결과],
                   [외부결과키],
                   [사유]
            FROM dbo.[전송시도] WHERE ID=@전송시도ID
            INTERSECT
            SELECT @전송시도_전송,
                   @전송시도_시도번호,
                   @전송시도_관측번호,
                   @전송시도_관측시각,
                   @전송시도_결과,
                   @전송시도_외부결과키,
                   @전송시도_사유
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @전송ID = NULL;
        SET @전송시도ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-038 · 출처와 회원키로만 고객을 식별한다. 홈페이지 재조회가 승인 이력을 임의로 초기화하지 않게 한다
CREATE OR ALTER PROCEDURE dbo.GL_P038_고객동기화
    @실행주체 nvarchar(180),
    @고객_출처 bigint,
    @고객_회원키 nvarchar(180),
    @고객_표시명 nvarchar(160),
    @고객_연락참조 nvarchar(180),
    @고객_가입원문 bigint,
    @고객_가입상태 nvarchar(24),
    @고객_기대표시명 nvarchar(160),
    @고객_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @고객ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @고객ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @고객_출처 IS NULL
        OR @고객_회원키 IS NULL OR LEN(@고객_회원키) = 0
        OR @고객_표시명 IS NULL OR LEN(@고객_표시명) = 0
        OR @고객_가입상태 IS NULL OR LEN(@고객_가입상태) = 0
        OR @고객_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-038'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @고객ID = ID
        FROM dbo.[고객] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @고객_출처 AND [회원키] = @고객_회원키;
        IF @고객ID IS NULL OR NOT EXISTS (
            SELECT [표시명],
                   [연락참조],
                   [가입원문],
                   [가입상태]
            FROM dbo.[고객] WHERE ID=@고객ID
            INTERSECT
            SELECT @고객_표시명,
                   @고객_연락참조,
                   @고객_가입원문,
                   @고객_가입상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @고객ID = NULL;




        IF CASE WHEN (@고객_신규=1
                OR EXISTS(SELECT 1
                FROM dbo.고객 WITH (UPDLOCK, HOLDLOCK)
                WHERE 출처=@고객_출처
                AND 회원키=@고객_회원키
                AND 가입상태=@고객_가입상태)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 고객 반영
        SELECT @고객ID = ID
        FROM dbo.[고객] WITH (UPDLOCK, HOLDLOCK)
        WHERE [출처] = @고객_출처 AND [회원키] = @고객_회원키;
        IF @고객ID IS NULL
        BEGIN
            IF @고객_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[고객] (
                [출처],
                [회원키],
                [표시명],
                [연락참조],
                [가입원문],
                [가입상태]
            )
            VALUES (
                @고객_출처,
                @고객_회원키,
                @고객_표시명,
                @고객_연락참조,
                @고객_가입원문,
                @고객_가입상태
            );
            SET @고객ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [표시명],
                   [연락참조],
                   [가입원문],
                   [가입상태]
            FROM dbo.[고객] WHERE ID=@고객ID
            INTERSECT
            SELECT @고객_표시명,
                   @고객_연락참조,
                   @고객_가입원문,
                   @고객_가입상태
        )
        BEGIN
            IF @고객_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[고객]
            SET [표시명] = @고객_표시명,
                [연락참조] = @고객_연락참조,
                [가입원문] = @고객_가입원문,
                [가입상태] = @고객_가입상태
            WHERE ID = @고객ID AND EXISTS (SELECT [표시명] INTERSECT SELECT @고객_기대표시명);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @고객ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-039 · 심사할 고객 신청과 반영 미확인 상태를 구분한다. 사내 계정은 조회하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P039_가입대기조회
    @실행주체 nvarchar(180),
    @고객_가입상태 nvarchar(24),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @고객_가입상태 IS NULL OR LEN(@고객_가입상태) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-039'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[출처],
               r.[회원키],
               r.[표시명],
               r.[연락참조],
               r.[가입원문],
               r.[가입상태]
        INTO #조회범위
        FROM dbo.[고객] AS r
        WHERE r.[가입상태] = @고객_가입상태;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [출처],
               [회원키],
               [표시명],
               [연락참조],
               [가입원문],
               [가입상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-040 · 처리키별 순번을 추가한다. 홈페이지에서 확인한 결과만 승인 또는 반려로 반영한다
CREATE OR ALTER PROCEDURE dbo.GL_P040_가입결과확인
    @실행주체 nvarchar(180),
    @가입심사_고객 bigint,
    @가입심사_처리키 uniqueidentifier,
    @가입심사_순번 int,
    @가입심사_심사자 bigint,
    @가입심사_결정 nvarchar(24),
    @가입심사_반영상태 nvarchar(24),
    @가입심사_시각 datetime2(3),
    @고객_ID bigint,
    @고객_가입상태 nvarchar(24),
    @고객_기대가입상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @가입심사ID bigint OUTPUT,
    @고객ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @가입심사ID = NULL;
    SET @고객ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @가입심사_고객 IS NULL
        OR @가입심사_처리키 IS NULL
        OR @가입심사_순번 IS NULL
        OR @가입심사_심사자 IS NULL
        OR @가입심사_결정 IS NULL OR LEN(@가입심사_결정) = 0
        OR @가입심사_반영상태 IS NULL OR LEN(@가입심사_반영상태) = 0
        OR @가입심사_시각 IS NULL
        OR @고객_ID IS NULL
        OR @고객_가입상태 IS NULL OR LEN(@고객_가입상태) = 0
        OR @고객_기대가입상태 IS NULL OR LEN(@고객_기대가입상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-040'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @가입심사ID = ID
        FROM dbo.[가입심사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [처리키] = @가입심사_처리키 AND [순번] = @가입심사_순번;
        IF @가입심사ID IS NULL OR NOT EXISTS (
            SELECT [고객],
                   [처리키],
                   [순번],
                   [심사자],
                   [결정],
                   [반영상태],
                   [시각]
            FROM dbo.[가입심사] WHERE ID=@가입심사ID
            INTERSECT
            SELECT @가입심사_고객,
                   @가입심사_처리키,
                   @가입심사_순번,
                   @가입심사_심사자,
                   @가입심사_결정,
                   @가입심사_반영상태,
                   @가입심사_시각
        ) SET @일치 = 0;
        SELECT @고객ID = ID
        FROM dbo.[고객] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @고객_ID;
        IF @고객ID IS NULL OR NOT EXISTS (
            SELECT [가입상태]
            FROM dbo.[고객] WHERE ID=@고객ID
            INTERSECT
            SELECT @고객_가입상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @가입심사ID = NULL;
        SET @고객ID = NULL;




        IF CASE WHEN (@가입심사_고객=@고객_ID
                AND ((@가입심사_반영상태=N'확인'
                AND @고객_가입상태=@가입심사_결정)
                OR (@가입심사_반영상태<>N'확인'
                AND @고객_가입상태=N'미확인'))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 가입심사 반영
        SELECT @가입심사ID = ID
        FROM dbo.[가입심사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [처리키] = @가입심사_처리키 AND [순번] = @가입심사_순번;
        IF @가입심사ID IS NULL
        BEGIN
            INSERT INTO dbo.[가입심사] (
                [고객],
                [처리키],
                [순번],
                [심사자],
                [결정],
                [반영상태],
                [시각]
            )
            VALUES (
                @가입심사_고객,
                @가입심사_처리키,
                @가입심사_순번,
                @가입심사_심사자,
                @가입심사_결정,
                @가입심사_반영상태,
                @가입심사_시각
            );
            SET @가입심사ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [고객],
                   [처리키],
                   [순번],
                   [심사자],
                   [결정],
                   [반영상태],
                   [시각]
            FROM dbo.[가입심사] WHERE ID=@가입심사ID
            INTERSECT
            SELECT @가입심사_고객,
                   @가입심사_처리키,
                   @가입심사_순번,
                   @가입심사_심사자,
                   @가입심사_결정,
                   @가입심사_반영상태,
                   @가입심사_시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 고객 반영
        SELECT @고객ID = ID
        FROM dbo.[고객] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @고객_ID;
        IF @고객ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [가입상태]
            FROM dbo.[고객] WHERE ID=@고객ID
            INTERSECT
            SELECT @고객_가입상태
        )
        BEGIN
            UPDATE dbo.[고객]
            SET [가입상태] = @고객_가입상태
            WHERE ID = @고객ID AND EXISTS (SELECT [가입상태] INTERSECT SELECT @고객_기대가입상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @가입심사ID = NULL;
        SET @고객ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-041 · 신청 원문 하나에 접수한다. 동일인 근거가 없을 때 고객은 비운다
CREATE OR ALTER PROCEDURE dbo.GL_P041_체험접수
    @실행주체 nvarchar(180),
    @체험신청_원문 bigint,
    @체험신청_고객 bigint,
    @체험신청_신청시각 datetime2(3),
    @체험신청_연락참조 nvarchar(180),
    @체험신청_다음연락시각 datetime2(3),
    @체험신청_상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @체험신청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @체험신청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @체험신청_원문 IS NULL
        OR @체험신청_신청시각 IS NULL
        OR @체험신청_상태 IS NULL OR LEN(@체험신청_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-041'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @체험신청ID = ID
        FROM dbo.[체험신청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [원문] = @체험신청_원문;
        IF @체험신청ID IS NULL OR NOT EXISTS (
            SELECT [원문],
                   [고객],
                   [신청시각],
                   [연락참조],
                   [다음연락시각],
                   [상태]
            FROM dbo.[체험신청] WHERE ID=@체험신청ID
            INTERSECT
            SELECT @체험신청_원문,
                   @체험신청_고객,
                   @체험신청_신청시각,
                   @체험신청_연락참조,
                   @체험신청_다음연락시각,
                   @체험신청_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @체험신청ID = NULL;




        -- 체험신청 반영
        SELECT @체험신청ID = ID
        FROM dbo.[체험신청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [원문] = @체험신청_원문;
        IF @체험신청ID IS NULL
        BEGIN
            INSERT INTO dbo.[체험신청] (
                [원문],
                [고객],
                [신청시각],
                [연락참조],
                [다음연락시각],
                [상태]
            )
            VALUES (
                @체험신청_원문,
                @체험신청_고객,
                @체험신청_신청시각,
                @체험신청_연락참조,
                @체험신청_다음연락시각,
                @체험신청_상태
            );
            SET @체험신청ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [원문],
                   [고객],
                   [신청시각],
                   [연락참조],
                   [다음연락시각],
                   [상태]
            FROM dbo.[체험신청] WHERE ID=@체험신청ID
            INTERSECT
            SELECT @체험신청_원문,
                   @체험신청_고객,
                   @체험신청_신청시각,
                   @체험신청_연락참조,
                   @체험신청_다음연락시각,
                   @체험신청_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @체험신청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-042 · 접근 가능한 미종료 신청만 반환하고 연락참조 부재 시 발신하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P042_연락대상조회
    @실행주체 nvarchar(180),
    @체험신청_상태 nvarchar(24),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @체험신청_상태 IS NULL OR LEN(@체험신청_상태) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-042'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[원문],
               r.[고객],
               r.[신청시각],
               r.[연락참조],
               r.[다음연락시각],
               r.[상태]
        INTO #조회범위
        FROM dbo.[체험신청] AS r
        WHERE r.[상태] = @체험신청_상태
          AND (r.상태<>N'종료');
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [원문],
               [고객],
               [신청시각],
               [연락참조],
               [다음연락시각],
               [상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-043 · 해당 체험의 상담 경과와 다음 일정만 변경한다. 문의 참조는 비운다
CREATE OR ALTER PROCEDURE dbo.GL_P043_체험연락기록
    @실행주체 nvarchar(180),
    @상담경과_경과키 uniqueidentifier,
    @상담경과_문의 bigint,
    @상담경과_체험 bigint,
    @상담경과_직원 bigint,
    @상담경과_인수자 bigint,
    @상담경과_전송 bigint,
    @상담경과_구분 nvarchar(80),
    @상담경과_내용 nvarchar(max),
    @상담경과_시각 datetime2(3),
    @체험신청_ID bigint,
    @체험신청_다음연락시각 datetime2(3),
    @체험신청_상태 nvarchar(24),
    @체험신청_기대다음연락시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @상담경과ID bigint OUTPUT,
    @체험신청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @상담경과ID = NULL;
    SET @체험신청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @상담경과_경과키 IS NULL
        OR @상담경과_직원 IS NULL
        OR @상담경과_구분 IS NULL OR LEN(@상담경과_구분) = 0
        OR @상담경과_내용 IS NULL OR LEN(@상담경과_내용) = 0
        OR @상담경과_시각 IS NULL
        OR @체험신청_ID IS NULL
        OR @체험신청_상태 IS NULL OR LEN(@체험신청_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-043'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @상담경과ID = ID
        FROM dbo.[상담경과] WITH (UPDLOCK, HOLDLOCK)
        WHERE [경과키] = @상담경과_경과키;
        IF @상담경과ID IS NULL OR NOT EXISTS (
            SELECT [경과키],
                   [문의],
                   [체험],
                   [직원],
                   [인수자],
                   [전송],
                   [구분],
                   [내용],
                   [시각]
            FROM dbo.[상담경과] WHERE ID=@상담경과ID
            INTERSECT
            SELECT @상담경과_경과키,
                   @상담경과_문의,
                   @상담경과_체험,
                   @상담경과_직원,
                   @상담경과_인수자,
                   @상담경과_전송,
                   @상담경과_구분,
                   @상담경과_내용,
                   @상담경과_시각
        ) SET @일치 = 0;
        SELECT @체험신청ID = ID
        FROM dbo.[체험신청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @체험신청_ID;
        IF @체험신청ID IS NULL OR NOT EXISTS (
            SELECT [상태],
                   [다음연락시각]
            FROM dbo.[체험신청] WHERE ID=@체험신청ID
            INTERSECT
            SELECT @체험신청_상태,
                   @체험신청_다음연락시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @상담경과ID = NULL;
        SET @체험신청ID = NULL;




        IF CASE WHEN (@상담경과_체험=@체험신청_ID
                AND @상담경과_문의 IS NULL
                AND EXISTS(SELECT 1
                FROM dbo.체험신청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@체험신청_ID
                AND 연락참조 IS NOT NULL)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 상담경과 반영
        SELECT @상담경과ID = ID
        FROM dbo.[상담경과] WITH (UPDLOCK, HOLDLOCK)
        WHERE [경과키] = @상담경과_경과키;
        IF @상담경과ID IS NULL
        BEGIN
            INSERT INTO dbo.[상담경과] (
                [경과키],
                [문의],
                [체험],
                [직원],
                [인수자],
                [전송],
                [구분],
                [내용],
                [시각]
            )
            VALUES (
                @상담경과_경과키,
                @상담경과_문의,
                @상담경과_체험,
                @상담경과_직원,
                @상담경과_인수자,
                @상담경과_전송,
                @상담경과_구분,
                @상담경과_내용,
                @상담경과_시각
            );
            SET @상담경과ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [경과키],
                   [문의],
                   [체험],
                   [직원],
                   [인수자],
                   [전송],
                   [구분],
                   [내용],
                   [시각]
            FROM dbo.[상담경과] WHERE ID=@상담경과ID
            INTERSECT
            SELECT @상담경과_경과키,
                   @상담경과_문의,
                   @상담경과_체험,
                   @상담경과_직원,
                   @상담경과_인수자,
                   @상담경과_전송,
                   @상담경과_구분,
                   @상담경과_내용,
                   @상담경과_시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 체험신청 반영
        SELECT @체험신청ID = ID
        FROM dbo.[체험신청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @체험신청_ID;
        IF @체험신청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태],
                   [다음연락시각]
            FROM dbo.[체험신청] WHERE ID=@체험신청ID
            INTERSECT
            SELECT @체험신청_상태,
                   @체험신청_다음연락시각
        )
        BEGIN
            UPDATE dbo.[체험신청]
            SET [상태] = @체험신청_상태,
                [다음연락시각] = @체험신청_다음연락시각
            WHERE ID = @체험신청ID AND EXISTS (SELECT [다음연락시각] INTERSECT SELECT @체험신청_기대다음연락시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @상담경과ID = NULL;
        SET @체험신청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-044 · 같은 신청과 결제키로 취소·환불까지 대조한다. 공급처 확인 전 전환 확정에 쓰지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P044_결제근거동기화
    @실행주체 nvarchar(180),
    @체험결제_체험 bigint,
    @체험결제_결제키 nvarchar(180),
    @체험결제_확인시각 datetime2(3),
    @체험결제_결제시각 datetime2(3),
    @체험결제_상태 nvarchar(24),
    @체험결제_기대확인시각 datetime2(3),
    @체험결제_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @체험결제ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @체험결제ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @체험결제_체험 IS NULL
        OR @체험결제_결제키 IS NULL OR LEN(@체험결제_결제키) = 0
        OR @체험결제_확인시각 IS NULL
        OR @체험결제_결제시각 IS NULL
        OR @체험결제_상태 IS NULL OR LEN(@체험결제_상태) = 0
        OR @체험결제_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-044'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @체험결제ID = ID
        FROM dbo.[체험결제] WITH (UPDLOCK, HOLDLOCK)
        WHERE [체험] = @체험결제_체험 AND [결제키] = @체험결제_결제키;
        IF @체험결제ID IS NULL OR NOT EXISTS (
            SELECT [확인시각],
                   [결제시각],
                   [상태]
            FROM dbo.[체험결제] WHERE ID=@체험결제ID
            INTERSECT
            SELECT @체험결제_확인시각,
                   @체험결제_결제시각,
                   @체험결제_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @체험결제ID = NULL;




        -- 체험결제 반영
        SELECT @체험결제ID = ID
        FROM dbo.[체험결제] WITH (UPDLOCK, HOLDLOCK)
        WHERE [체험] = @체험결제_체험 AND [결제키] = @체험결제_결제키;
        IF @체험결제ID IS NULL
        BEGIN
            IF @체험결제_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[체험결제] ([체험], [결제키], [확인시각], [결제시각], [상태])
            VALUES (
                @체험결제_체험,
                @체험결제_결제키,
                @체험결제_확인시각,
                @체험결제_결제시각,
                @체험결제_상태
            );
            SET @체험결제ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [확인시각],
                   [결제시각],
                   [상태]
            FROM dbo.[체험결제] WHERE ID=@체험결제ID
            INTERSECT
            SELECT @체험결제_확인시각,
                   @체험결제_결제시각,
                   @체험결제_상태
        )
        BEGIN
            IF @체험결제_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[체험결제]
            SET [확인시각] = @체험결제_확인시각,
                [결제시각] = @체험결제_결제시각,
                [상태] = @체험결제_상태
            WHERE ID = @체험결제ID AND EXISTS (SELECT [확인시각] INTERSECT SELECT @체험결제_기대확인시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @체험결제ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-045 · 원문 또는 채팅 하나로 중복 접수를 막고 담당자 없는 신청은 미배정으로 연다
CREATE OR ALTER PROCEDURE dbo.GL_P045_문의접수
    @실행주체 nvarchar(180),
    @문의_원문 bigint,
    @문의_채팅 bigint,
    @문의_고객 bigint,
    @문의_담당자 bigint,
    @문의_접수시각 datetime2(3),
    @문의_기한 datetime2(3),
    @문의_해결시각 datetime2(3),
    @문의_상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @문의ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @문의ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @문의_접수시각 IS NULL
        OR @문의_상태 IS NULL OR LEN(@문의_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-045'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @문의ID = ID
        FROM dbo.[문의] WITH (UPDLOCK, HOLDLOCK)
        WHERE ((@문의_원문 IS NOT NULL AND 원문=@문의_원문) OR (@문의_채팅 IS NOT NULL AND 채팅=@문의_채팅));
        IF @문의ID IS NULL OR NOT EXISTS (
            SELECT [원문],
                   [채팅],
                   [고객],
                   [담당자],
                   [접수시각],
                   [기한],
                   [해결시각],
                   [상태]
            FROM dbo.[문의] WHERE ID=@문의ID
            INTERSECT
            SELECT @문의_원문,
                   @문의_채팅,
                   @문의_고객,
                   @문의_담당자,
                   @문의_접수시각,
                   @문의_기한,
                   @문의_해결시각,
                   @문의_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @문의ID = NULL;




        IF CASE WHEN (@문의_상태=N'미배정' AND @문의_담당자 IS NULL) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 문의 반영
        SELECT @문의ID = ID
        FROM dbo.[문의] WITH (UPDLOCK, HOLDLOCK)
        WHERE ((@문의_원문 IS NOT NULL AND 원문=@문의_원문) OR (@문의_채팅 IS NOT NULL AND 채팅=@문의_채팅));
        IF @문의ID IS NULL
        BEGIN
            INSERT INTO dbo.[문의] (
                [원문],
                [채팅],
                [고객],
                [담당자],
                [접수시각],
                [기한],
                [해결시각],
                [상태]
            )
            VALUES (
                @문의_원문,
                @문의_채팅,
                @문의_고객,
                @문의_담당자,
                @문의_접수시각,
                @문의_기한,
                @문의_해결시각,
                @문의_상태
            );
            SET @문의ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [원문],
                   [채팅],
                   [고객],
                   [담당자],
                   [접수시각],
                   [기한],
                   [해결시각],
                   [상태]
            FROM dbo.[문의] WHERE ID=@문의ID
            INTERSECT
            SELECT @문의_원문,
                   @문의_채팅,
                   @문의_고객,
                   @문의_담당자,
                   @문의_접수시각,
                   @문의_기한,
                   @문의_해결시각,
                   @문의_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @문의ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-046 · 허용된 고객 범위에서 미배정과 본인 담당 상태를 구분해 기한과 접수시각을 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P046_문의대기조회
    @실행주체 nvarchar(180),
    @문의_상태 nvarchar(24),
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @문의_상태 IS NULL OR LEN(@문의_상태) = 0
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-046'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[원문],
               r.[채팅],
               r.[고객],
               r.[담당자],
               r.[접수시각],
               r.[기한],
               r.[해결시각],
               r.[상태]
        INTO #조회범위
        FROM dbo.[문의] AS r
        WHERE r.[상태] = @문의_상태
          AND r.[접수시각] >= @시작
          AND r.[접수시각] < @끝
          AND ((r.담당자 IS NULL OR r.담당자=@본인));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [원문],
               [채팅],
               [고객],
               [담당자],
               [접수시각],
               [기한],
               [해결시각],
               [상태]
        FROM #조회범위
        ORDER BY 기한 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-047 · 허용된 문의의 인계와 답변 경과를 시간 순으로 대조한다
CREATE OR ALTER PROCEDURE dbo.GL_P047_상담이력조회
    @실행주체 nvarchar(180),
    @상담경과_문의 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @상담경과_문의 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-047'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[경과키],
               r.[문의],
               r.[체험],
               r.[직원],
               r.[인수자],
               r.[전송],
               r.[구분],
               r.[내용],
               r.[시각]
        INTO #조회범위
        FROM dbo.[상담경과] AS r
        WHERE r.[문의] = @상담경과_문의
          AND (EXISTS (SELECT 1 FROM dbo.문의 z WHERE z.ID=r.문의 AND (z.담당자 IS NULL OR z.담당자=@본인)));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [경과키],
               [문의],
               [체험],
               [직원],
               [인수자],
               [전송],
               [구분],
               [내용],
               [시각]
        FROM #조회범위
        ORDER BY 시각 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-048 · 인계·답변·해결을 구분한다. 인계면 현재 담당자를 바꾸고 답변이면 성공 전송을 대조한다. 해결에만 해결시각을 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P048_상담경과반영
    @실행주체 nvarchar(180),
    @상담경과_경과키 uniqueidentifier,
    @상담경과_문의 bigint,
    @상담경과_체험 bigint,
    @상담경과_직원 bigint,
    @상담경과_인수자 bigint,
    @상담경과_전송 bigint,
    @상담경과_구분 nvarchar(80),
    @상담경과_내용 nvarchar(max),
    @상담경과_시각 datetime2(3),
    @문의_ID bigint,
    @문의_담당자 bigint,
    @문의_해결시각 datetime2(3),
    @문의_상태 nvarchar(24),
    @문의_기대담당자 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @상담경과ID bigint OUTPUT,
    @문의ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @상담경과ID = NULL;
    SET @문의ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @상담경과_경과키 IS NULL
        OR @상담경과_직원 IS NULL
        OR @상담경과_구분 IS NULL OR LEN(@상담경과_구분) = 0
        OR @상담경과_내용 IS NULL OR LEN(@상담경과_내용) = 0
        OR @상담경과_시각 IS NULL
        OR @문의_ID IS NULL
        OR @문의_상태 IS NULL OR LEN(@문의_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-048'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @상담경과ID = ID
        FROM dbo.[상담경과] WITH (UPDLOCK, HOLDLOCK)
        WHERE [경과키] = @상담경과_경과키;
        IF @상담경과ID IS NULL OR NOT EXISTS (
            SELECT [경과키],
                   [문의],
                   [체험],
                   [직원],
                   [인수자],
                   [전송],
                   [구분],
                   [내용],
                   [시각]
            FROM dbo.[상담경과] WHERE ID=@상담경과ID
            INTERSECT
            SELECT @상담경과_경과키,
                   @상담경과_문의,
                   @상담경과_체험,
                   @상담경과_직원,
                   @상담경과_인수자,
                   @상담경과_전송,
                   @상담경과_구분,
                   @상담경과_내용,
                   @상담경과_시각
        ) SET @일치 = 0;
        SELECT @문의ID = ID
        FROM dbo.[문의] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @문의_ID;
        IF @문의ID IS NULL OR NOT EXISTS (
            SELECT [담당자],
                   [상태],
                   [해결시각]
            FROM dbo.[문의] WHERE ID=@문의ID
            INTERSECT
            SELECT @문의_담당자,
                   @문의_상태,
                   @문의_해결시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @상담경과ID = NULL;
        SET @문의ID = NULL;




        IF CASE WHEN (@상담경과_문의=@문의_ID
                AND (@상담경과_전송 IS NULL
                OR EXISTS(SELECT 1
                FROM dbo.전송 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@상담경과_전송
                AND 상태=N'성공'))
                AND ((@문의_상태=N'해결'
                AND @문의_해결시각 IS NOT NULL)
                OR (@문의_상태<>N'해결'
                AND @문의_해결시각 IS NULL))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 상담경과 반영
        SELECT @상담경과ID = ID
        FROM dbo.[상담경과] WITH (UPDLOCK, HOLDLOCK)
        WHERE [경과키] = @상담경과_경과키;
        IF @상담경과ID IS NULL
        BEGIN
            INSERT INTO dbo.[상담경과] (
                [경과키],
                [문의],
                [체험],
                [직원],
                [인수자],
                [전송],
                [구분],
                [내용],
                [시각]
            )
            VALUES (
                @상담경과_경과키,
                @상담경과_문의,
                @상담경과_체험,
                @상담경과_직원,
                @상담경과_인수자,
                @상담경과_전송,
                @상담경과_구분,
                @상담경과_내용,
                @상담경과_시각
            );
            SET @상담경과ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [경과키],
                   [문의],
                   [체험],
                   [직원],
                   [인수자],
                   [전송],
                   [구분],
                   [내용],
                   [시각]
            FROM dbo.[상담경과] WHERE ID=@상담경과ID
            INTERSECT
            SELECT @상담경과_경과키,
                   @상담경과_문의,
                   @상담경과_체험,
                   @상담경과_직원,
                   @상담경과_인수자,
                   @상담경과_전송,
                   @상담경과_구분,
                   @상담경과_내용,
                   @상담경과_시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 문의 반영
        SELECT @문의ID = ID
        FROM dbo.[문의] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @문의_ID;
        IF @문의ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [담당자],
                   [상태],
                   [해결시각]
            FROM dbo.[문의] WHERE ID=@문의ID
            INTERSECT
            SELECT @문의_담당자,
                   @문의_상태,
                   @문의_해결시각
        )
        BEGIN
            UPDATE dbo.[문의]
            SET [담당자] = @문의_담당자,
                [상태] = @문의_상태,
                [해결시각] = @문의_해결시각
            WHERE ID = @문의ID AND EXISTS (SELECT [담당자] INTERSECT SELECT @문의_기대담당자);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @상담경과ID = NULL;
        SET @문의ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-049 · 질문키별 새 판본을 등록하고 기존 전달본을 보존한다
CREATE OR ALTER PROCEDURE dbo.GL_P049_표준문구개정
    @실행주체 nvarchar(180),
    @표준답변_질문키 nvarchar(80),
    @표준답변_판번호 int,
    @표준답변_질문 nvarchar(500),
    @표준답변_답변 nvarchar(max),
    @표준답변_작성자 bigint,
    @표준답변_등록시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @표준답변ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @표준답변ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @표준답변_질문키 IS NULL OR LEN(@표준답변_질문키) = 0
        OR @표준답변_판번호 IS NULL
        OR @표준답변_질문 IS NULL OR LEN(@표준답변_질문) = 0
        OR @표준답변_답변 IS NULL OR LEN(@표준답변_답변) = 0
        OR @표준답변_작성자 IS NULL
        OR @표준답변_등록시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-049'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @표준답변ID = ID
        FROM dbo.[표준답변] WITH (UPDLOCK, HOLDLOCK)
        WHERE [질문키] = @표준답변_질문키 AND [판번호] = @표준답변_판번호;
        IF @표준답변ID IS NULL OR NOT EXISTS (
            SELECT [질문키],
                   [판번호],
                   [질문],
                   [답변],
                   [작성자],
                   [등록시각]
            FROM dbo.[표준답변] WHERE ID=@표준답변ID
            INTERSECT
            SELECT @표준답변_질문키,
                   @표준답변_판번호,
                   @표준답변_질문,
                   @표준답변_답변,
                   @표준답변_작성자,
                   @표준답변_등록시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @표준답변ID = NULL;




        -- 표준답변 반영
        SELECT @표준답변ID = ID
        FROM dbo.[표준답변] WITH (UPDLOCK, HOLDLOCK)
        WHERE [질문키] = @표준답변_질문키 AND [판번호] = @표준답변_판번호;
        IF @표준답변ID IS NULL
        BEGIN
            INSERT INTO dbo.[표준답변] (
                [질문키],
                [판번호],
                [질문],
                [답변],
                [작성자],
                [등록시각]
            )
            VALUES (
                @표준답변_질문키,
                @표준답변_판번호,
                @표준답변_질문,
                @표준답변_답변,
                @표준답변_작성자,
                @표준답변_등록시각
            );
            SET @표준답변ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [질문키],
                   [판번호],
                   [질문],
                   [답변],
                   [작성자],
                   [등록시각]
            FROM dbo.[표준답변] WHERE ID=@표준답변ID
            INTERSECT
            SELECT @표준답변_질문키,
                   @표준답변_판번호,
                   @표준답변_질문,
                   @표준답변_답변,
                   @표준답변_작성자,
                   @표준답변_등록시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @표준답변ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-050 · 최대 판번호 문구 하나를 제공한다
CREATE OR ALTER PROCEDURE dbo.GL_P050_표준답변조회
    @실행주체 nvarchar(180),
    @표준답변_질문키 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @표준답변_질문키 IS NULL OR LEN(@표준답변_질문키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-050'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT TOP (1) r.[ID],
               r.[질문키],
               r.[판번호],
               r.[질문],
               r.[답변],
               r.[작성자],
               r.[등록시각]
        INTO #조회범위
        FROM dbo.[표준답변] AS r
        WHERE r.[질문키] = @표준답변_질문키
        ORDER BY ID ASC;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [질문키],
               [판번호],
               [질문],
               [답변],
               [작성자],
               [등록시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-051 · 실제 전달 성공 경과에만 내부 평가를 남긴다
CREATE OR ALTER PROCEDURE dbo.GL_P051_전달답변평가
    @실행주체 nvarchar(180),
    @상담평가_경과 bigint,
    @상담평가_평가자 bigint,
    @상담평가_평가시각 datetime2(3),
    @상담평가_내부의견 nvarchar(max),
    @상담평가_표준답변 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @상담평가ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @상담평가ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @상담평가_경과 IS NULL
        OR @상담평가_평가자 IS NULL
        OR @상담평가_평가시각 IS NULL
        OR @상담평가_내부의견 IS NULL OR LEN(@상담평가_내부의견) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-051'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @상담평가ID = ID
        FROM dbo.[상담평가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [경과] = @상담평가_경과 AND [평가자] = @상담평가_평가자 AND [평가시각] = @상담평가_평가시각;
        IF @상담평가ID IS NULL OR NOT EXISTS (
            SELECT [경과],
                   [평가자],
                   [평가시각],
                   [내부의견],
                   [표준답변]
            FROM dbo.[상담평가] WHERE ID=@상담평가ID
            INTERSECT
            SELECT @상담평가_경과,
                   @상담평가_평가자,
                   @상담평가_평가시각,
                   @상담평가_내부의견,
                   @상담평가_표준답변
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @상담평가ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.상담경과 c WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.전송 t WITH (UPDLOCK, HOLDLOCK) ON c.전송=t.ID
                WHERE c.ID=@상담평가_경과
                AND t.상태=N'성공')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 상담평가 반영
        SELECT @상담평가ID = ID
        FROM dbo.[상담평가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [경과] = @상담평가_경과 AND [평가자] = @상담평가_평가자 AND [평가시각] = @상담평가_평가시각;
        IF @상담평가ID IS NULL
        BEGIN
            INSERT INTO dbo.[상담평가] ([경과], [평가자], [평가시각], [내부의견], [표준답변])
            VALUES (
                @상담평가_경과,
                @상담평가_평가자,
                @상담평가_평가시각,
                @상담평가_내부의견,
                @상담평가_표준답변
            );
            SET @상담평가ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [경과],
                   [평가자],
                   [평가시각],
                   [내부의견],
                   [표준답변]
            FROM dbo.[상담평가] WHERE ID=@상담평가ID
            INTERSECT
            SELECT @상담평가_경과,
                   @상담평가_평가자,
                   @상담평가_평가시각,
                   @상담평가_내부의견,
                   @상담평가_표준답변
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @상담평가ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-052 · 제휴사와 계약키로 판본을 구분한다. 종료일보다 늦은 시작은 거부한다
CREATE OR ALTER PROCEDURE dbo.GL_P052_계약개정
    @실행주체 nvarchar(180),
    @제휴계약_제휴사키 nvarchar(80),
    @제휴계약_계약키 nvarchar(80),
    @제휴계약_판번호 int,
    @제휴계약_제휴사명 nvarchar(160),
    @제휴계약_연락참조 nvarchar(180),
    @제휴계약_시작일 date,
    @제휴계약_종료일 date,
    @제휴계약_조건 nvarchar(max),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @제휴계약ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @제휴계약ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @제휴계약_제휴사키 IS NULL OR LEN(@제휴계약_제휴사키) = 0
        OR @제휴계약_계약키 IS NULL OR LEN(@제휴계약_계약키) = 0
        OR @제휴계약_판번호 IS NULL
        OR @제휴계약_제휴사명 IS NULL OR LEN(@제휴계약_제휴사명) = 0
        OR @제휴계약_연락참조 IS NULL OR LEN(@제휴계약_연락참조) = 0
        OR @제휴계약_시작일 IS NULL
        OR @제휴계약_조건 IS NULL OR LEN(@제휴계약_조건) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-052'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @제휴계약ID = ID
        FROM dbo.[제휴계약] WITH (UPDLOCK, HOLDLOCK)
        WHERE [제휴사키] = @제휴계약_제휴사키 AND [계약키] = @제휴계약_계약키 AND [판번호] = @제휴계약_판번호;
        IF @제휴계약ID IS NULL OR NOT EXISTS (
            SELECT [제휴사키],
                   [계약키],
                   [판번호],
                   [제휴사명],
                   [연락참조],
                   [시작일],
                   [종료일],
                   [조건]
            FROM dbo.[제휴계약] WHERE ID=@제휴계약ID
            INTERSECT
            SELECT @제휴계약_제휴사키,
                   @제휴계약_계약키,
                   @제휴계약_판번호,
                   @제휴계약_제휴사명,
                   @제휴계약_연락참조,
                   @제휴계약_시작일,
                   @제휴계약_종료일,
                   @제휴계약_조건
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @제휴계약ID = NULL;




        -- 제휴계약 반영
        SELECT @제휴계약ID = ID
        FROM dbo.[제휴계약] WITH (UPDLOCK, HOLDLOCK)
        WHERE [제휴사키] = @제휴계약_제휴사키 AND [계약키] = @제휴계약_계약키 AND [판번호] = @제휴계약_판번호;
        IF @제휴계약ID IS NULL
        BEGIN
            INSERT INTO dbo.[제휴계약] (
                [제휴사키],
                [계약키],
                [판번호],
                [제휴사명],
                [연락참조],
                [시작일],
                [종료일],
                [조건]
            )
            VALUES (
                @제휴계약_제휴사키,
                @제휴계약_계약키,
                @제휴계약_판번호,
                @제휴계약_제휴사명,
                @제휴계약_연락참조,
                @제휴계약_시작일,
                @제휴계약_종료일,
                @제휴계약_조건
            );
            SET @제휴계약ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [제휴사키],
                   [계약키],
                   [판번호],
                   [제휴사명],
                   [연락참조],
                   [시작일],
                   [종료일],
                   [조건]
            FROM dbo.[제휴계약] WHERE ID=@제휴계약ID
            INTERSECT
            SELECT @제휴계약_제휴사키,
                   @제휴계약_계약키,
                   @제휴계약_판번호,
                   @제휴계약_제휴사명,
                   @제휴계약_연락참조,
                   @제휴계약_시작일,
                   @제휴계약_종료일,
                   @제휴계약_조건
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @제휴계약ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-053 · 계약과 메일 판본을 대조하고 검수자와 유효기간이 모두 확인된 경우만 확인 상태로 둔다
CREATE OR ALTER PROCEDURE dbo.GL_P053_행사검수반영
    @실행주체 nvarchar(180),
    @행사_계약 bigint,
    @행사_판본 bigint,
    @행사_행사키 nvarchar(80),
    @행사_상품명 nvarchar(160),
    @행사_대상 nvarchar(500),
    @행사_할인코드 nvarchar(80),
    @행사_조건 nvarchar(max),
    @행사_시작시각 datetime2(3),
    @행사_종료시각 datetime2(3),
    @행사_검수자 bigint,
    @행사_상태 nvarchar(24),
    @행사_기대계약 bigint,
    @행사_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @행사ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @행사ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @행사_계약 IS NULL
        OR @행사_판본 IS NULL
        OR @행사_행사키 IS NULL OR LEN(@행사_행사키) = 0
        OR @행사_상품명 IS NULL OR LEN(@행사_상품명) = 0
        OR @행사_대상 IS NULL OR LEN(@행사_대상) = 0
        OR @행사_조건 IS NULL OR LEN(@행사_조건) = 0
        OR @행사_상태 IS NULL OR LEN(@행사_상태) = 0
        OR @행사_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-053'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @행사ID = ID
        FROM dbo.[행사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [판본] = @행사_판본 AND [행사키] = @행사_행사키;
        IF @행사ID IS NULL OR NOT EXISTS (
            SELECT [계약],
                   [상품명],
                   [대상],
                   [할인코드],
                   [조건],
                   [시작시각],
                   [종료시각],
                   [검수자],
                   [상태]
            FROM dbo.[행사] WHERE ID=@행사ID
            INTERSECT
            SELECT @행사_계약,
                   @행사_상품명,
                   @행사_대상,
                   @행사_할인코드,
                   @행사_조건,
                   @행사_시작시각,
                   @행사_종료시각,
                   @행사_검수자,
                   @행사_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @행사ID = NULL;




        IF CASE WHEN (@행사_상태<>N'확인' OR (@행사_검수자 IS NOT NULL AND @행사_시작시각<@행사_종료시각)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 행사 반영
        SELECT @행사ID = ID
        FROM dbo.[행사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [판본] = @행사_판본 AND [행사키] = @행사_행사키;
        IF @행사ID IS NULL
        BEGIN
            IF @행사_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[행사] (
                [계약],
                [판본],
                [행사키],
                [상품명],
                [대상],
                [할인코드],
                [조건],
                [시작시각],
                [종료시각],
                [검수자],
                [상태]
            )
            VALUES (
                @행사_계약,
                @행사_판본,
                @행사_행사키,
                @행사_상품명,
                @행사_대상,
                @행사_할인코드,
                @행사_조건,
                @행사_시작시각,
                @행사_종료시각,
                @행사_검수자,
                @행사_상태
            );
            SET @행사ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [계약],
                   [상품명],
                   [대상],
                   [할인코드],
                   [조건],
                   [시작시각],
                   [종료시각],
                   [검수자],
                   [상태]
            FROM dbo.[행사] WHERE ID=@행사ID
            INTERSECT
            SELECT @행사_계약,
                   @행사_상품명,
                   @행사_대상,
                   @행사_할인코드,
                   @행사_조건,
                   @행사_시작시각,
                   @행사_종료시각,
                   @행사_검수자,
                   @행사_상태
        )
        BEGIN
            IF @행사_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[행사]
            SET [계약] = @행사_계약,
                [상품명] = @행사_상품명,
                [대상] = @행사_대상,
                [할인코드] = @행사_할인코드,
                [조건] = @행사_조건,
                [시작시각] = @행사_시작시각,
                [종료시각] = @행사_종료시각,
                [검수자] = @행사_검수자,
                [상태] = @행사_상태
            WHERE ID = @행사ID AND EXISTS (SELECT [계약] INTERSECT SELECT @행사_기대계약);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @행사ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-054 · 현재 유효하고 확인된 행사 중 해당 계약의 최신 메일 조건만 사용한다
CREATE OR ALTER PROCEDURE dbo.GL_P054_유효할인조회
    @실행주체 nvarchar(180),
    @행사_계약 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @행사_계약 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-054'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[계약],
               r.[판본],
               r.[행사키],
               r.[상품명],
               r.[대상],
               r.[할인코드],
               r.[조건],
               r.[시작시각],
               r.[종료시각],
               r.[검수자],
               r.[상태]
        INTO #조회범위
        FROM dbo.[행사] AS r
        WHERE r.[계약] = @행사_계약
          AND (r.상태=N'확인'
                  AND r.시작시각<=@지금
                  AND r.종료시각>@지금
                  AND EXISTS (SELECT 1
                  FROM dbo.제휴계약 c
                  WHERE c.ID=r.계약
                  AND c.시작일<=CONVERT(date,@지금)
                  AND (c.종료일 IS NULL
                  OR c.종료일>=CONVERT(date,@지금)))
                  AND NOT EXISTS (SELECT 1
                  FROM dbo.행사 z
                  WHERE z.계약=r.계약
                  AND z.행사키=r.행사키
                  AND z.ID>r.ID));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [계약],
               [판본],
               [행사키],
               [상품명],
               [대상],
               [할인코드],
               [조건],
               [시작시각],
               [종료시각],
               [검수자],
               [상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-055 · 채널 외부키별 확인 시각을 기록한다. 타 채널 감시 설정을 만들지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P055_채널권한동기화
    @실행주체 nvarchar(180),
    @채널_외부키 nvarchar(180),
    @채널_채널명 nvarchar(160),
    @채널_인증참조 nvarchar(80),
    @채널_권한확인시각 datetime2(3),
    @채널_활성여부 bit,
    @채널_기대채널명 nvarchar(160),
    @채널_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @채널ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @채널ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @채널_외부키 IS NULL OR LEN(@채널_외부키) = 0
        OR @채널_채널명 IS NULL OR LEN(@채널_채널명) = 0
        OR @채널_활성여부 IS NULL
        OR @채널_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-055'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @채널ID = ID
        FROM dbo.[채널] WITH (UPDLOCK, HOLDLOCK)
        WHERE [외부키] = @채널_외부키;
        IF @채널ID IS NULL OR NOT EXISTS (
            SELECT [채널명],
                   [인증참조],
                   [권한확인시각],
                   [활성여부]
            FROM dbo.[채널] WHERE ID=@채널ID
            INTERSECT
            SELECT @채널_채널명,
                   @채널_인증참조,
                   @채널_권한확인시각,
                   @채널_활성여부
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @채널ID = NULL;




        -- 채널 반영
        SELECT @채널ID = ID
        FROM dbo.[채널] WITH (UPDLOCK, HOLDLOCK)
        WHERE [외부키] = @채널_외부키;
        IF @채널ID IS NULL
        BEGIN
            IF @채널_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[채널] ([외부키], [채널명], [인증참조], [권한확인시각], [활성여부])
            VALUES (@채널_외부키, @채널_채널명, @채널_인증참조, @채널_권한확인시각, @채널_활성여부);
            SET @채널ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [채널명],
                   [인증참조],
                   [권한확인시각],
                   [활성여부]
            FROM dbo.[채널] WHERE ID=@채널ID
            INTERSECT
            SELECT @채널_채널명,
                   @채널_인증참조,
                   @채널_권한확인시각,
                   @채널_활성여부
        )
        BEGIN
            IF @채널_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[채널]
            SET [채널명] = @채널_채널명,
                [인증참조] = @채널_인증참조,
                [권한확인시각] = @채널_권한확인시각,
                [활성여부] = @채널_활성여부
            WHERE ID = @채널ID AND EXISTS (SELECT [채널명] INTERSECT SELECT @채널_기대채널명);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @채널ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-056 · 활성 채널·지정 진행자를 대조하고 동일 회차 재접속은 기존 방송을 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P056_방송연결등록
    @실행주체 nvarchar(180),
    @방송_채널 bigint,
    @방송_외부키 nvarchar(180),
    @방송_진행자 bigint,
    @방송_제목 nvarchar(500),
    @방송_시작시각 datetime2(3),
    @방송_종료시각 datetime2(3),
    @방송_상태 nvarchar(24),
    @방송_마지막수신위치 nvarchar(180),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @방송ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @방송ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @방송_채널 IS NULL
        OR @방송_외부키 IS NULL OR LEN(@방송_외부키) = 0
        OR @방송_진행자 IS NULL
        OR @방송_제목 IS NULL OR LEN(@방송_제목) = 0
        OR @방송_상태 IS NULL OR LEN(@방송_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-056'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @방송ID = ID
        FROM dbo.[방송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [채널] = @방송_채널 AND [외부키] = @방송_외부키;
        IF @방송ID IS NULL OR NOT EXISTS (
            SELECT [채널],
                   [외부키],
                   [진행자],
                   [제목],
                   [시작시각],
                   [종료시각],
                   [상태],
                   [마지막수신위치]
            FROM dbo.[방송] WHERE ID=@방송ID
            INTERSECT
            SELECT @방송_채널,
                   @방송_외부키,
                   @방송_진행자,
                   @방송_제목,
                   @방송_시작시각,
                   @방송_종료시각,
                   @방송_상태,
                   @방송_마지막수신위치
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @방송ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.채널 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@방송_채널
                AND 활성여부=1
                AND 권한확인시각 IS NOT NULL)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 방송 반영
        SELECT @방송ID = ID
        FROM dbo.[방송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [채널] = @방송_채널 AND [외부키] = @방송_외부키;
        IF @방송ID IS NULL
        BEGIN
            INSERT INTO dbo.[방송] (
                [채널],
                [외부키],
                [진행자],
                [제목],
                [시작시각],
                [종료시각],
                [상태],
                [마지막수신위치]
            )
            VALUES (
                @방송_채널,
                @방송_외부키,
                @방송_진행자,
                @방송_제목,
                @방송_시작시각,
                @방송_종료시각,
                @방송_상태,
                @방송_마지막수신위치
            );
            SET @방송ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [채널],
                   [외부키],
                   [진행자],
                   [제목],
                   [시작시각],
                   [종료시각],
                   [상태],
                   [마지막수신위치]
            FROM dbo.[방송] WHERE ID=@방송ID
            INTERSECT
            SELECT @방송_채널,
                   @방송_외부키,
                   @방송_진행자,
                   @방송_제목,
                   @방송_시작시각,
                   @방송_종료시각,
                   @방송_상태,
                   @방송_마지막수신위치
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @방송ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-057 · 연결을 재개할 방송의 수신 위치와 종료 여부를 돌려준다
CREATE OR ALTER PROCEDURE dbo.GL_P057_방송복구조회
    @실행주체 nvarchar(180),
    @방송_채널 bigint,
    @방송_외부키 nvarchar(180),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @방송_채널 IS NULL
        OR @방송_외부키 IS NULL OR LEN(@방송_외부키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-057'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[채널],
               r.[외부키],
               r.[진행자],
               r.[제목],
               r.[시작시각],
               r.[종료시각],
               r.[상태],
               r.[마지막수신위치]
        INTO #조회범위
        FROM dbo.[방송] AS r
        WHERE r.[채널] = @방송_채널
          AND r.[외부키] = @방송_외부키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [채널],
               [외부키],
               [진행자],
               [제목],
               [시작시각],
               [종료시각],
               [상태],
               [마지막수신위치]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-058 · 준비·진행·단절 사이의 유효 전환과 현재 수신 위치만 반영한다. 종료 방송은 제외한다
CREATE OR ALTER PROCEDURE dbo.GL_P058_방송위치반영
    @실행주체 nvarchar(180),
    @방송_ID bigint,
    @방송_시작시각 datetime2(3),
    @방송_상태 nvarchar(24),
    @방송_마지막수신위치 nvarchar(180),
    @방송_기대시작시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @방송ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @방송ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @방송_ID IS NULL
        OR @방송_상태 IS NULL OR LEN(@방송_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-058'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @방송ID = ID
        FROM dbo.[방송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @방송_ID;
        IF @방송ID IS NULL OR NOT EXISTS (
            SELECT [상태],
                   [마지막수신위치],
                   [시작시각]
            FROM dbo.[방송] WHERE ID=@방송ID
            INTERSECT
            SELECT @방송_상태,
                   @방송_마지막수신위치,
                   @방송_시작시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @방송ID = NULL;




        IF CASE WHEN (@방송_상태<>N'종료'
                AND EXISTS(SELECT 1
                FROM dbo.방송 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@방송_ID
                AND 상태<>N'종료')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 방송 반영
        SELECT @방송ID = ID
        FROM dbo.[방송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @방송_ID;
        IF @방송ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태],
                   [마지막수신위치],
                   [시작시각]
            FROM dbo.[방송] WHERE ID=@방송ID
            INTERSECT
            SELECT @방송_상태,
                   @방송_마지막수신위치,
                   @방송_시작시각
        )
        BEGIN
            UPDATE dbo.[방송]
            SET [상태] = @방송_상태,
                [마지막수신위치] = @방송_마지막수신위치,
                [시작시각] = @방송_시작시각
            WHERE ID = @방송ID AND EXISTS (SELECT [시작시각] INTERSECT SELECT @방송_기대시작시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @방송ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-059 · 방송과 외부 사건키로 중복을 구분한다. 일반 채팅 전체를 보존하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P059_채팅사건수신
    @실행주체 nvarchar(180),
    @채팅사건_방송 bigint,
    @채팅사건_외부키 nvarchar(180),
    @채팅사건_참여키 nvarchar(180),
    @채팅사건_유형 nvarchar(80),
    @채팅사건_발생시각 datetime2(3),
    @채팅사건_질문내용 nvarchar(max),
    @채팅사건_조치결과 nvarchar(80),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @채팅사건ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @채팅사건ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @채팅사건_방송 IS NULL
        OR @채팅사건_외부키 IS NULL OR LEN(@채팅사건_외부키) = 0
        OR @채팅사건_참여키 IS NULL OR LEN(@채팅사건_참여키) = 0
        OR @채팅사건_유형 IS NULL OR LEN(@채팅사건_유형) = 0
        OR @채팅사건_발생시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-059'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @채팅사건ID = ID
        FROM dbo.[채팅사건] WITH (UPDLOCK, HOLDLOCK)
        WHERE [방송] = @채팅사건_방송 AND [외부키] = @채팅사건_외부키;
        IF @채팅사건ID IS NULL OR NOT EXISTS (
            SELECT [방송],
                   [외부키],
                   [참여키],
                   [유형],
                   [발생시각],
                   [질문내용],
                   [조치결과]
            FROM dbo.[채팅사건] WHERE ID=@채팅사건ID
            INTERSECT
            SELECT @채팅사건_방송,
                   @채팅사건_외부키,
                   @채팅사건_참여키,
                   @채팅사건_유형,
                   @채팅사건_발생시각,
                   @채팅사건_질문내용,
                   @채팅사건_조치결과
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @채팅사건ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.방송 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@채팅사건_방송
                AND 상태=N'진행')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 채팅사건 반영
        SELECT @채팅사건ID = ID
        FROM dbo.[채팅사건] WITH (UPDLOCK, HOLDLOCK)
        WHERE [방송] = @채팅사건_방송 AND [외부키] = @채팅사건_외부키;
        IF @채팅사건ID IS NULL
        BEGIN
            INSERT INTO dbo.[채팅사건] (
                [방송],
                [외부키],
                [참여키],
                [유형],
                [발생시각],
                [질문내용],
                [조치결과]
            )
            VALUES (
                @채팅사건_방송,
                @채팅사건_외부키,
                @채팅사건_참여키,
                @채팅사건_유형,
                @채팅사건_발생시각,
                @채팅사건_질문내용,
                @채팅사건_조치결과
            );
            SET @채팅사건ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [방송],
                   [외부키],
                   [참여키],
                   [유형],
                   [발생시각],
                   [질문내용],
                   [조치결과]
            FROM dbo.[채팅사건] WHERE ID=@채팅사건ID
            INTERSECT
            SELECT @채팅사건_방송,
                   @채팅사건_외부키,
                   @채팅사건_참여키,
                   @채팅사건_유형,
                   @채팅사건_발생시각,
                   @채팅사건_질문내용,
                   @채팅사건_조치결과
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @채팅사건ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-060 · 인사는 참여자, 후원·낭독은 사건으로 식별한다. 채팅 성공과 음성 실패를 구분한다
CREATE OR ALTER PROCEDURE dbo.GL_P060_채팅조치기록
    @실행주체 nvarchar(180),
    @채팅조치_방송 bigint,
    @채팅조치_사건 bigint,
    @채팅조치_조치종류 nvarchar(80),
    @채팅조치_대상키 nvarchar(180),
    @채팅조치_전송 bigint,
    @채팅조치_상태 nvarchar(24),
    @채팅조치_기대사건 bigint,
    @채팅조치_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @채팅조치ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @채팅조치ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @채팅조치_방송 IS NULL
        OR @채팅조치_사건 IS NULL
        OR @채팅조치_조치종류 IS NULL OR LEN(@채팅조치_조치종류) = 0
        OR @채팅조치_대상키 IS NULL OR LEN(@채팅조치_대상키) = 0
        OR @채팅조치_상태 IS NULL OR LEN(@채팅조치_상태) = 0
        OR @채팅조치_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-060'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @채팅조치ID = ID
        FROM dbo.[채팅조치] WITH (UPDLOCK, HOLDLOCK)
        WHERE [방송] = @채팅조치_방송 AND [조치종류] = @채팅조치_조치종류 AND [대상키] = @채팅조치_대상키;
        IF @채팅조치ID IS NULL OR NOT EXISTS (
            SELECT [사건],
                   [전송],
                   [상태]
            FROM dbo.[채팅조치] WHERE ID=@채팅조치ID
            INTERSECT
            SELECT @채팅조치_사건,
                   @채팅조치_전송,
                   @채팅조치_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @채팅조치ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.채팅사건 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@채팅조치_사건
                AND 방송=@채팅조치_방송)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 채팅조치 반영
        SELECT @채팅조치ID = ID
        FROM dbo.[채팅조치] WITH (UPDLOCK, HOLDLOCK)
        WHERE [방송] = @채팅조치_방송 AND [조치종류] = @채팅조치_조치종류 AND [대상키] = @채팅조치_대상키;
        IF @채팅조치ID IS NULL
        BEGIN
            IF @채팅조치_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[채팅조치] ([방송], [사건], [조치종류], [대상키], [전송], [상태])
            VALUES (
                @채팅조치_방송,
                @채팅조치_사건,
                @채팅조치_조치종류,
                @채팅조치_대상키,
                @채팅조치_전송,
                @채팅조치_상태
            );
            SET @채팅조치ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [사건],
                   [전송],
                   [상태]
            FROM dbo.[채팅조치] WHERE ID=@채팅조치ID
            INTERSECT
            SELECT @채팅조치_사건,
                   @채팅조치_전송,
                   @채팅조치_상태
        )
        BEGIN
            IF @채팅조치_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[채팅조치]
            SET [사건] = @채팅조치_사건,
                [전송] = @채팅조치_전송,
                [상태] = @채팅조치_상태
            WHERE ID = @채팅조치ID AND EXISTS (SELECT [사건] INTERSECT SELECT @채팅조치_기대사건);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @채팅조치ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-061 · 지표는 60·30·10초 중 하나, 공지는 문안을 지정한다. 변경 시 이전 예약을 중지한다
CREATE OR ALTER PROCEDURE dbo.GL_P061_예약안내지정
    @실행주체 nvarchar(180),
    @방송예약_방송 bigint,
    @방송예약_예약키 uniqueidentifier,
    @방송예약_문안 bigint,
    @방송예약_발표 bigint,
    @방송예약_예고초 int,
    @방송예약_반복초 int,
    @방송예약_다음시각 datetime2(3),
    @방송예약_상태 nvarchar(24),
    @방송예약_기대방송 bigint,
    @방송예약_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @방송예약ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @방송예약ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @방송예약_방송 IS NULL
        OR @방송예약_예약키 IS NULL
        OR @방송예약_상태 IS NULL OR LEN(@방송예약_상태) = 0
        OR @방송예약_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-061'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @방송예약ID = ID
        FROM dbo.[방송예약] WITH (UPDLOCK, HOLDLOCK)
        WHERE [예약키] = @방송예약_예약키;
        IF @방송예약ID IS NULL OR NOT EXISTS (
            SELECT [방송],
                   [문안],
                   [발표],
                   [예고초],
                   [반복초],
                   [다음시각],
                   [상태]
            FROM dbo.[방송예약] WHERE ID=@방송예약ID
            INTERSECT
            SELECT @방송예약_방송,
                   @방송예약_문안,
                   @방송예약_발표,
                   @방송예약_예고초,
                   @방송예약_반복초,
                   @방송예약_다음시각,
                   @방송예약_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @방송예약ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.방송 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@방송예약_방송
                AND 상태=N'진행')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 방송예약 반영
        SELECT @방송예약ID = ID
        FROM dbo.[방송예약] WITH (UPDLOCK, HOLDLOCK)
        WHERE [예약키] = @방송예약_예약키;
        IF @방송예약ID IS NULL
        BEGIN
            IF @방송예약_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[방송예약] (
                [방송],
                [예약키],
                [문안],
                [발표],
                [예고초],
                [반복초],
                [다음시각],
                [상태]
            )
            VALUES (
                @방송예약_방송,
                @방송예약_예약키,
                @방송예약_문안,
                @방송예약_발표,
                @방송예약_예고초,
                @방송예약_반복초,
                @방송예약_다음시각,
                @방송예약_상태
            );
            SET @방송예약ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [방송],
                   [문안],
                   [발표],
                   [예고초],
                   [반복초],
                   [다음시각],
                   [상태]
            FROM dbo.[방송예약] WHERE ID=@방송예약ID
            INTERSECT
            SELECT @방송예약_방송,
                   @방송예약_문안,
                   @방송예약_발표,
                   @방송예약_예고초,
                   @방송예약_반복초,
                   @방송예약_다음시각,
                   @방송예약_상태
        )
        BEGIN
            IF @방송예약_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[방송예약]
            SET [방송] = @방송예약_방송,
                [문안] = @방송예약_문안,
                [발표] = @방송예약_발표,
                [예고초] = @방송예약_예고초,
                [반복초] = @방송예약_반복초,
                [다음시각] = @방송예약_다음시각,
                [상태] = @방송예약_상태
            WHERE ID = @방송예약ID AND EXISTS (SELECT [방송] INTERSECT SELECT @방송예약_기대방송);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @방송예약ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-062 · 진행 방송의 활성 예약에서 다음시각이 현재 이하인 항목만 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P062_예약도래조회
    @실행주체 nvarchar(180),
    @방송예약_방송 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @방송예약_방송 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-062'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[방송],
               r.[예약키],
               r.[문안],
               r.[발표],
               r.[예고초],
               r.[반복초],
               r.[다음시각],
               r.[상태]
        INTO #조회범위
        FROM dbo.[방송예약] AS r
        WHERE r.[방송] = @방송예약_방송
          AND (r.상태 IN (N'대기',N'진행')
                  AND r.다음시각<=@지금
                  AND EXISTS (SELECT 1
                  FROM dbo.방송 b
                  WHERE b.ID=r.방송
                  AND b.상태=N'진행'));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [방송],
               [예약키],
               [문안],
               [발표],
               [예고초],
               [반복초],
               [다음시각],
               [상태]
        FROM #조회범위
        ORDER BY 다음시각 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-063 · 동일 채팅 사건을 한 번 반영하고 수신 결과를 함께 남긴다. 점수는 계산하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P063_출석사건확정
    @실행주체 nvarchar(180),
    @출석_사건 bigint,
    @출석_확인시각 datetime2(3),
    @통지수신_통지 bigint,
    @통지수신_수신자키 nvarchar(180),
    @통지수신_결과 nvarchar(24),
    @통지수신_처리시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @출석ID bigint OUTPUT,
    @통지수신ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @출석ID = NULL;
    SET @통지수신ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @출석_사건 IS NULL
        OR @출석_확인시각 IS NULL
        OR @통지수신_통지 IS NULL
        OR @통지수신_수신자키 IS NULL OR LEN(@통지수신_수신자키) = 0
        OR @통지수신_결과 IS NULL OR LEN(@통지수신_결과) = 0
        OR @통지수신_처리시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-063'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @출석ID = ID
        FROM dbo.[출석] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건] = @출석_사건;
        IF @출석ID IS NULL OR NOT EXISTS (
            SELECT [사건],
                   [확인시각]
            FROM dbo.[출석] WHERE ID=@출석ID
            INTERSECT
            SELECT @출석_사건,
                   @출석_확인시각
        ) SET @일치 = 0;
        SELECT @통지수신ID = ID
        FROM dbo.[통지수신] WITH (UPDLOCK, HOLDLOCK)
        WHERE [통지] = @통지수신_통지 AND [수신자키] = @통지수신_수신자키;
        IF @통지수신ID IS NULL OR NOT EXISTS (
            SELECT [통지],
                   [수신자키],
                   [결과],
                   [처리시각]
            FROM dbo.[통지수신] WHERE ID=@통지수신ID
            INTERSECT
            SELECT @통지수신_통지,
                   @통지수신_수신자키,
                   @통지수신_결과,
                   @통지수신_처리시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @출석ID = NULL;
        SET @통지수신ID = NULL;




        IF CASE WHEN (@통지수신_결과=N'반영'
                AND EXISTS(SELECT 1
                FROM dbo.통지대기 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@통지수신_통지
                AND (만료시각 IS NULL
                OR 만료시각>@지금)
                AND 대상참조=CONVERT(nvarchar(180),@출석_사건))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 출석 반영
        SELECT @출석ID = ID
        FROM dbo.[출석] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건] = @출석_사건;
        IF @출석ID IS NULL
        BEGIN
            INSERT INTO dbo.[출석] ([사건], [확인시각])
            VALUES (@출석_사건, @출석_확인시각);
            SET @출석ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [사건],
                   [확인시각]
            FROM dbo.[출석] WHERE ID=@출석ID
            INTERSECT
            SELECT @출석_사건,
                   @출석_확인시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 통지수신 반영
        SELECT @통지수신ID = ID
        FROM dbo.[통지수신] WITH (UPDLOCK, HOLDLOCK)
        WHERE [통지] = @통지수신_통지 AND [수신자키] = @통지수신_수신자키;
        IF @통지수신ID IS NULL
        BEGIN
            INSERT INTO dbo.[통지수신] ([통지], [수신자키], [결과], [처리시각])
            VALUES (@통지수신_통지, @통지수신_수신자키, @통지수신_결과, @통지수신_처리시각);
            SET @통지수신ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [통지],
                   [수신자키],
                   [결과],
                   [처리시각]
            FROM dbo.[통지수신] WHERE ID=@통지수신ID
            INTERSECT
            SELECT @통지수신_통지,
                   @통지수신_수신자키,
                   @통지수신_결과,
                   @통지수신_처리시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @출석ID = NULL;
        SET @통지수신ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-064 · 출석이 연결된 사건만 반환한다. 참여자 수는 별도 구분하고 적립 이력으로 사용하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P064_방송출석조회
    @실행주체 nvarchar(180),
    @채팅사건_방송 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @채팅사건_방송 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-064'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[방송],
               r.[외부키],
               r.[참여키],
               r.[유형],
               r.[발생시각],
               r.[조치결과]
        INTO #조회범위
        FROM dbo.[채팅사건] AS r
        WHERE r.[방송] = @채팅사건_방송
          AND (EXISTS (SELECT 1 FROM dbo.출석 z WHERE z.사건=r.ID));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [방송],
               [외부키],
               [참여키],
               [유형],
               [발생시각],
               [조치결과]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-065 · 진행 중 방송에 새 회차를 연다. 같은 회차 재개로 기존 명단을 비우지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P065_응모회차개시
    @실행주체 nvarchar(180),
    @이벤트_방송 bigint,
    @이벤트_회차 int,
    @이벤트_행사명 nvarchar(160),
    @이벤트_시작시각 datetime2(3),
    @이벤트_마감시각 datetime2(3),
    @이벤트_상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @이벤트ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @이벤트ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @이벤트_방송 IS NULL
        OR @이벤트_회차 IS NULL
        OR @이벤트_행사명 IS NULL OR LEN(@이벤트_행사명) = 0
        OR @이벤트_시작시각 IS NULL
        OR @이벤트_상태 IS NULL OR LEN(@이벤트_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-065'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @이벤트ID = ID
        FROM dbo.[이벤트] WITH (UPDLOCK, HOLDLOCK)
        WHERE [방송] = @이벤트_방송 AND [회차] = @이벤트_회차;
        IF @이벤트ID IS NULL OR NOT EXISTS (
            SELECT [방송],
                   [회차],
                   [행사명],
                   [시작시각],
                   [마감시각],
                   [상태]
            FROM dbo.[이벤트] WHERE ID=@이벤트ID
            INTERSECT
            SELECT @이벤트_방송,
                   @이벤트_회차,
                   @이벤트_행사명,
                   @이벤트_시작시각,
                   @이벤트_마감시각,
                   @이벤트_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @이벤트ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.방송 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@이벤트_방송
                AND 상태=N'진행')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF CASE WHEN (@이벤트_상태=N'진행' AND @이벤트_마감시각 IS NULL) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 이벤트 반영
        SELECT @이벤트ID = ID
        FROM dbo.[이벤트] WITH (UPDLOCK, HOLDLOCK)
        WHERE [방송] = @이벤트_방송 AND [회차] = @이벤트_회차;
        IF @이벤트ID IS NULL
        BEGIN
            INSERT INTO dbo.[이벤트] (
                [방송],
                [회차],
                [행사명],
                [시작시각],
                [마감시각],
                [상태]
            )
            VALUES (
                @이벤트_방송,
                @이벤트_회차,
                @이벤트_행사명,
                @이벤트_시작시각,
                @이벤트_마감시각,
                @이벤트_상태
            );
            SET @이벤트ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [방송],
                   [회차],
                   [행사명],
                   [시작시각],
                   [마감시각],
                   [상태]
            FROM dbo.[이벤트] WHERE ID=@이벤트ID
            INTERSECT
            SELECT @이벤트_방송,
                   @이벤트_회차,
                   @이벤트_행사명,
                   @이벤트_시작시각,
                   @이벤트_마감시각,
                   @이벤트_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @이벤트ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-066 · 같은 방송에 속하고 회차가 진행 중인 사건만 명단에 넣는다
CREATE OR ALTER PROCEDURE dbo.GL_P066_응모사건접수
    @실행주체 nvarchar(180),
    @응모_이벤트 bigint,
    @응모_사건 bigint,
    @응모_접수시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @응모ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @응모ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @응모_이벤트 IS NULL
        OR @응모_사건 IS NULL
        OR @응모_접수시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-066'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @응모ID = ID
        FROM dbo.[응모] WITH (UPDLOCK, HOLDLOCK)
        WHERE [이벤트] = @응모_이벤트 AND [사건] = @응모_사건;
        IF @응모ID IS NULL OR NOT EXISTS (
            SELECT [이벤트],
                   [사건],
                   [접수시각]
            FROM dbo.[응모] WHERE ID=@응모ID
            INTERSECT
            SELECT @응모_이벤트,
                   @응모_사건,
                   @응모_접수시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @응모ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.이벤트 e WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.채팅사건 c WITH (UPDLOCK, HOLDLOCK) ON c.방송=e.방송
                WHERE e.ID=@응모_이벤트
                AND c.ID=@응모_사건
                AND e.상태=N'진행'
                AND c.발생시각>=e.시작시각)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 응모 반영
        SELECT @응모ID = ID
        FROM dbo.[응모] WITH (UPDLOCK, HOLDLOCK)
        WHERE [이벤트] = @응모_이벤트 AND [사건] = @응모_사건;
        IF @응모ID IS NULL
        BEGIN
            INSERT INTO dbo.[응모] ([이벤트], [사건], [접수시각])
            VALUES (@응모_이벤트, @응모_사건, @응모_접수시각);
            SET @응모ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [이벤트],
                   [사건],
                   [접수시각]
            FROM dbo.[응모] WHERE ID=@응모ID
            INTERSECT
            SELECT @응모_이벤트,
                   @응모_사건,
                   @응모_접수시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @응모ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-067 · 진행 회차를 마감 또는 취소하고 마감 후 추가 접수는 막는다
CREATE OR ALTER PROCEDURE dbo.GL_P067_응모마감
    @실행주체 nvarchar(180),
    @이벤트_ID bigint,
    @이벤트_마감시각 datetime2(3),
    @이벤트_상태 nvarchar(24),
    @이벤트_기대마감시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @이벤트ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @이벤트ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @이벤트_ID IS NULL
        OR @이벤트_상태 IS NULL OR LEN(@이벤트_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-067'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @이벤트ID = ID
        FROM dbo.[이벤트] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @이벤트_ID;
        IF @이벤트ID IS NULL OR NOT EXISTS (
            SELECT [상태],
                   [마감시각]
            FROM dbo.[이벤트] WHERE ID=@이벤트ID
            INTERSECT
            SELECT @이벤트_상태,
                   @이벤트_마감시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @이벤트ID = NULL;




        IF CASE WHEN (@이벤트_상태 IN(N'취소',N'마감')
                AND EXISTS(SELECT 1
                FROM dbo.이벤트 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@이벤트_ID
                AND 상태=N'진행'
                AND 시작시각<=@이벤트_마감시각)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 이벤트 반영
        SELECT @이벤트ID = ID
        FROM dbo.[이벤트] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @이벤트_ID;
        IF @이벤트ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태],
                   [마감시각]
            FROM dbo.[이벤트] WHERE ID=@이벤트ID
            INTERSECT
            SELECT @이벤트_상태,
                   @이벤트_마감시각
        )
        BEGIN
            UPDATE dbo.[이벤트]
            SET [상태] = @이벤트_상태,
                [마감시각] = @이벤트_마감시각
            WHERE ID = @이벤트ID AND EXISTS (SELECT [마감시각] INTERSECT SELECT @이벤트_기대마감시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @이벤트ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-068 · 해당 회차의 접수 사건을 반환한다. 추첨은 마감 명단에만 허용한다
CREATE OR ALTER PROCEDURE dbo.GL_P068_응모명단조회
    @실행주체 nvarchar(180),
    @응모_이벤트 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @응모_이벤트 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-068'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[이벤트],
               r.[사건],
               r.[접수시각]
        INTO #조회범위
        FROM dbo.[응모] AS r
        WHERE r.[이벤트] = @응모_이벤트;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [이벤트],
               [사건],
               [접수시각]
        FROM #조회범위
        ORDER BY 접수시각 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-069 · 회차별 마감 명단과 전달된 선정 목록을 대조한다. 기존 당첨이 있으면 재추첨을 막고 전체 목록을 일괄 등록한다
CREATE OR ALTER PROCEDURE dbo.GL_P069_추첨결과고정
    @실행주체 nvarchar(180),
    @당첨목록 dbo.GL_당첨목록 READONLY,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR NOT EXISTS (SELECT 1 FROM @당첨목록)
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-069'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        IF CASE WHEN ((SELECT COUNT_BIG(DISTINCT 순번)
                FROM @당첨목록)=(SELECT COUNT_BIG(1)
                FROM @당첨목록)
                AND (SELECT MIN(순번)
                FROM @당첨목록)=1
                AND (SELECT MAX(순번)
                FROM @당첨목록)=(SELECT COUNT_BIG(1)
                FROM @당첨목록)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF CASE WHEN ((SELECT COUNT(DISTINCT 이벤트)
                FROM @당첨목록)=1
                AND NOT EXISTS (SELECT 1
                FROM @당첨목록 a LEFT
                JOIN dbo.응모 r ON r.ID=a.응모
                AND r.이벤트=a.이벤트 LEFT
                JOIN dbo.이벤트 e ON e.ID=a.이벤트
                WHERE r.ID IS NULL
                OR e.상태<>N'마감')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF EXISTS (SELECT 1 FROM dbo.[당첨] WITH (UPDLOCK, HOLDLOCK) WHERE 이벤트=(SELECT MIN(이벤트) FROM @당첨목록))
        BEGIN
            IF CASE WHEN ((SELECT COUNT_BIG(1)
                    FROM dbo.[당첨]
                    WHERE 이벤트=(SELECT MIN(이벤트)
                    FROM @당첨목록))=(SELECT COUNT_BIG(1)
                    FROM @당첨목록)
                    AND NOT EXISTS (SELECT 이벤트, 순번, 응모, 추첨시각
                    FROM @당첨목록
                    EXCEPT SELECT 이벤트, 순번, 응모, 추첨시각
                    FROM dbo.[당첨]
                    WHERE 이벤트=(SELECT MIN(이벤트)
                    FROM @당첨목록))) THEN 1 ELSE 0 END = 0
                THROW 51021, N'업무 조건 불일치', 1;
        END
        ELSE
        BEGIN
            INSERT INTO dbo.[당첨] (이벤트, 순번, 응모, 추첨시각)
            SELECT 이벤트,
                   순번,
                   응모,
                   추첨시각
            FROM @당첨목록;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-070 · 기존 당첨과 같은 회차의 발표 전송을 연결한다. 전송 성공 후에만 확인시각을 채운다
CREATE OR ALTER PROCEDURE dbo.GL_P070_당첨발표연결
    @실행주체 nvarchar(180),
    @당첨발표_당첨 bigint,
    @당첨발표_전송 bigint,
    @당첨발표_확인시각 datetime2(3),
    @당첨발표_기대전송 bigint,
    @당첨발표_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @당첨발표ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @당첨발표ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @당첨발표_당첨 IS NULL
        OR @당첨발표_전송 IS NULL
        OR @당첨발표_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-070'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @당첨발표ID = ID
        FROM dbo.[당첨발표] WITH (UPDLOCK, HOLDLOCK)
        WHERE [당첨] = @당첨발표_당첨;
        IF @당첨발표ID IS NULL OR NOT EXISTS (
            SELECT [전송],
                   [확인시각]
            FROM dbo.[당첨발표] WHERE ID=@당첨발표ID
            INTERSECT
            SELECT @당첨발표_전송,
                   @당첨발표_확인시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @당첨발표ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.당첨 d WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.이벤트 e WITH (UPDLOCK, HOLDLOCK) ON e.ID=d.이벤트
                JOIN dbo.전송 t WITH (UPDLOCK, HOLDLOCK) ON t.방송=e.방송
                WHERE d.ID=@당첨발표_당첨
                AND t.ID=@당첨발표_전송
                AND (@당첨발표_확인시각 IS NULL
                OR t.상태=N'성공'))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 당첨발표 반영
        SELECT @당첨발표ID = ID
        FROM dbo.[당첨발표] WITH (UPDLOCK, HOLDLOCK)
        WHERE [당첨] = @당첨발표_당첨;
        IF @당첨발표ID IS NULL
        BEGIN
            IF @당첨발표_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[당첨발표] ([당첨], [전송], [확인시각])
            VALUES (@당첨발표_당첨, @당첨발표_전송, @당첨발표_확인시각);
            SET @당첨발표ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [전송],
                   [확인시각]
            FROM dbo.[당첨발표] WHERE ID=@당첨발표ID
            INTERSECT
            SELECT @당첨발표_전송,
                   @당첨발표_확인시각
        )
        BEGIN
            IF @당첨발표_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[당첨발표]
            SET [전송] = @당첨발표_전송,
                [확인시각] = @당첨발표_확인시각
            WHERE ID = @당첨발표ID AND EXISTS (SELECT [전송] INTERSECT SELECT @당첨발표_기대전송);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @당첨발표ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-071 · 확인시각이 있는 발표의 당첨만 지급 담당에게 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P071_당첨자조회
    @실행주체 nvarchar(180),
    @당첨_이벤트 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @당첨_이벤트 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-071'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[이벤트],
               r.[순번],
               r.[응모],
               r.[추첨시각]
        INTO #조회범위
        FROM dbo.[당첨] AS r
        WHERE r.[이벤트] = @당첨_이벤트
          AND (EXISTS (SELECT 1 FROM dbo.당첨발표 z WHERE z.당첨=r.ID AND z.확인시각 IS NOT NULL));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [이벤트],
               [순번],
               [응모],
               [추첨시각]
        FROM #조회범위
        ORDER BY 순번 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-072 · 확인 발표의 품목별 발송과 수령 시점을 구분한다. 이미 발송한 건은 다시 발송하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P072_경품처리
    @실행주체 nvarchar(180),
    @경품지급_발표 bigint,
    @경품지급_품목번호 int,
    @경품지급_품목명 nvarchar(160),
    @경품지급_수령참조 nvarchar(180),
    @경품지급_담당자 bigint,
    @경품지급_발송시각 datetime2(3),
    @경품지급_수령시각 datetime2(3),
    @경품지급_상태 nvarchar(24),
    @경품지급_기대품목명 nvarchar(160),
    @경품지급_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @경품지급ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @경품지급ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @경품지급_발표 IS NULL
        OR @경품지급_품목번호 IS NULL
        OR @경품지급_품목명 IS NULL OR LEN(@경품지급_품목명) = 0
        OR @경품지급_담당자 IS NULL
        OR @경품지급_상태 IS NULL OR LEN(@경품지급_상태) = 0
        OR @경품지급_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-072'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @경품지급ID = ID
        FROM dbo.[경품지급] WITH (UPDLOCK, HOLDLOCK)
        WHERE [발표] = @경품지급_발표 AND [품목번호] = @경품지급_품목번호;
        IF @경품지급ID IS NULL OR NOT EXISTS (
            SELECT [품목명],
                   [수령참조],
                   [담당자],
                   [발송시각],
                   [수령시각],
                   [상태]
            FROM dbo.[경품지급] WHERE ID=@경품지급ID
            INTERSECT
            SELECT @경품지급_품목명,
                   @경품지급_수령참조,
                   @경품지급_담당자,
                   @경품지급_발송시각,
                   @경품지급_수령시각,
                   @경품지급_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @경품지급ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.당첨발표 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@경품지급_발표
                AND 확인시각 IS NOT NULL)
                AND NOT EXISTS(SELECT 1
                FROM dbo.경품지급 WITH (UPDLOCK, HOLDLOCK)
                WHERE 발표=@경품지급_발표
                AND 품목번호=@경품지급_품목번호
                AND 발송시각 IS NOT NULL
                AND (발송시각<>@경품지급_발송시각
                OR @경품지급_발송시각 IS NULL))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 경품지급 반영
        SELECT @경품지급ID = ID
        FROM dbo.[경품지급] WITH (UPDLOCK, HOLDLOCK)
        WHERE [발표] = @경품지급_발표 AND [품목번호] = @경품지급_품목번호;
        IF @경품지급ID IS NULL
        BEGIN
            IF @경품지급_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[경품지급] (
                [발표],
                [품목번호],
                [품목명],
                [수령참조],
                [담당자],
                [발송시각],
                [수령시각],
                [상태]
            )
            VALUES (
                @경품지급_발표,
                @경품지급_품목번호,
                @경품지급_품목명,
                @경품지급_수령참조,
                @경품지급_담당자,
                @경품지급_발송시각,
                @경품지급_수령시각,
                @경품지급_상태
            );
            SET @경품지급ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [품목명],
                   [수령참조],
                   [담당자],
                   [발송시각],
                   [수령시각],
                   [상태]
            FROM dbo.[경품지급] WHERE ID=@경품지급ID
            INTERSECT
            SELECT @경품지급_품목명,
                   @경품지급_수령참조,
                   @경품지급_담당자,
                   @경품지급_발송시각,
                   @경품지급_수령시각,
                   @경품지급_상태
        )
        BEGIN
            IF @경품지급_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[경품지급]
            SET [품목명] = @경품지급_품목명,
                [수령참조] = @경품지급_수령참조,
                [담당자] = @경품지급_담당자,
                [발송시각] = @경품지급_발송시각,
                [수령시각] = @경품지급_수령시각,
                [상태] = @경품지급_상태
            WHERE ID = @경품지급ID AND EXISTS (SELECT [품목명] INTERSECT SELECT @경품지급_기대품목명);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @경품지급ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-073 · 종목·거래일과 관측 시점을 대조하고 기준 갱신 시 직전 판정을 초기화한다
CREATE OR ALTER PROCEDURE dbo.GL_P073_돌파감시설정
    @실행주체 nvarchar(180),
    @돌파감시_방송 bigint,
    @돌파감시_시장 nvarchar(80),
    @돌파감시_종목 nvarchar(80),
    @돌파감시_방향 nvarchar(24),
    @돌파감시_활성여부 bit,
    @돌파감시_최근근거 bigint,
    @돌파감시_직전충족 bit,
    @돌파감시_기대활성여부 bit,
    @돌파감시_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @돌파감시ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @돌파감시ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @돌파감시_방송 IS NULL
        OR @돌파감시_시장 IS NULL OR LEN(@돌파감시_시장) = 0
        OR @돌파감시_종목 IS NULL OR LEN(@돌파감시_종목) = 0
        OR @돌파감시_방향 IS NULL OR LEN(@돌파감시_방향) = 0
        OR @돌파감시_활성여부 IS NULL
        OR @돌파감시_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-073'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @돌파감시ID = ID
        FROM dbo.[돌파감시] WITH (UPDLOCK, HOLDLOCK)
        WHERE [방송] = @돌파감시_방송 AND [시장] = @돌파감시_시장 AND [종목] = @돌파감시_종목 AND [방향] = @돌파감시_방향;
        IF @돌파감시ID IS NULL OR NOT EXISTS (
            SELECT [활성여부],
                   [최근근거],
                   [직전충족]
            FROM dbo.[돌파감시] WHERE ID=@돌파감시ID
            INTERSECT
            SELECT @돌파감시_활성여부,
                   @돌파감시_최근근거,
                   @돌파감시_직전충족
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @돌파감시ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.방송 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@돌파감시_방송
                AND 상태=N'진행')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF CASE WHEN (@돌파감시_최근근거 IS NULL
                OR EXISTS(SELECT 1
                FROM dbo.시세근거 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@돌파감시_최근근거
                AND 종목=@돌파감시_종목
                AND 시장=@돌파감시_시장
                AND 지연여부=0)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 돌파감시 반영
        SELECT @돌파감시ID = ID
        FROM dbo.[돌파감시] WITH (UPDLOCK, HOLDLOCK)
        WHERE [방송] = @돌파감시_방송 AND [시장] = @돌파감시_시장 AND [종목] = @돌파감시_종목 AND [방향] = @돌파감시_방향;
        IF @돌파감시ID IS NULL
        BEGIN
            IF @돌파감시_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[돌파감시] (
                [방송],
                [시장],
                [종목],
                [방향],
                [활성여부],
                [최근근거],
                [직전충족]
            )
            VALUES (
                @돌파감시_방송,
                @돌파감시_시장,
                @돌파감시_종목,
                @돌파감시_방향,
                @돌파감시_활성여부,
                @돌파감시_최근근거,
                @돌파감시_직전충족
            );
            SET @돌파감시ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [활성여부],
                   [최근근거],
                   [직전충족]
            FROM dbo.[돌파감시] WHERE ID=@돌파감시ID
            INTERSECT
            SELECT @돌파감시_활성여부,
                   @돌파감시_최근근거,
                   @돌파감시_직전충족
        )
        BEGIN
            IF @돌파감시_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[돌파감시]
            SET [활성여부] = @돌파감시_활성여부,
                [최근근거] = @돌파감시_최근근거,
                [직전충족] = @돌파감시_직전충족
            WHERE ID = @돌파감시ID AND EXISTS (SELECT [활성여부] INTERSECT SELECT @돌파감시_기대활성여부);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @돌파감시ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-074 · 같은 방송에서 활성인 조건을 반환한다. 다른 회차에 복원하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P074_감시복구조회
    @실행주체 nvarchar(180),
    @돌파감시_방송 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @돌파감시_방송 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-074'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[방송],
               r.[시장],
               r.[종목],
               r.[방향],
               r.[활성여부],
               r.[최근근거],
               r.[직전충족]
        INTO #조회범위
        FROM dbo.[돌파감시] AS r
        WHERE r.[방송] = @돌파감시_방송
          AND (r.활성여부=1 AND EXISTS (SELECT 1 FROM dbo.방송 b WHERE b.ID=r.방송 AND b.상태=N'진행'));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [방송],
               [시장],
               [종목],
               [방향],
               [활성여부],
               [최근근거],
               [직전충족]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-075 · 해당 방송의 예약은 중지, 감시는 해제, 대기 전송만 취소한다. 이미 진행한 전송은 별도 결과 대조로 남긴다
CREATE OR ALTER PROCEDURE dbo.GL_P075_방송종료
    @실행주체 nvarchar(180),
    @방송_ID bigint,
    @방송_종료시각 datetime2(3),
    @방송_상태 nvarchar(24),
    @방송_기대종료시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @방송ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @방송ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @방송_ID IS NULL
        OR @방송_상태 IS NULL OR LEN(@방송_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-075'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @방송ID = ID
        FROM dbo.[방송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @방송_ID;
        IF @방송ID IS NULL OR NOT EXISTS (
            SELECT [상태],
                   [종료시각]
            FROM dbo.[방송] WHERE ID=@방송ID
            INTERSECT
            SELECT @방송_상태,
                   @방송_종료시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @방송ID = NULL;




        IF CASE WHEN (@방송_상태=N'종료' AND @방송_종료시각 IS NOT NULL) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 방송 반영
        SELECT @방송ID = ID
        FROM dbo.[방송] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @방송_ID;
        IF @방송ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태],
                   [종료시각]
            FROM dbo.[방송] WHERE ID=@방송ID
            INTERSECT
            SELECT @방송_상태,
                   @방송_종료시각
        )
        BEGIN
            UPDATE dbo.[방송]
            SET [상태] = @방송_상태,
                [종료시각] = @방송_종료시각
            WHERE ID = @방송ID AND EXISTS (SELECT [종료시각] INTERSECT SELECT @방송_기대종료시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        UPDATE dbo.[방송예약] SET 상태 = N'중지' WHERE 방송=@방송_ID AND 상태 IN(N'대기',N'진행');
        IF @@ROWCOUNT > 0 SET @변경 = 1;




        UPDATE dbo.[돌파감시] SET 활성여부 = 0 WHERE 방송=@방송_ID AND 활성여부=1;
        IF @@ROWCOUNT > 0 SET @변경 = 1;




        UPDATE dbo.[전송] SET 상태 = N'취소' WHERE 방송=@방송_ID AND 상태=N'대기';
        IF @@ROWCOUNT > 0 SET @변경 = 1;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @방송ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-076 · 초대·복구·추가 인증의 대상과 만료를 구분한다. 비밀 원문은 받지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P076_인증수단발급
    @실행주체 nvarchar(180),
    @인증요청_요청키 uniqueidentifier,
    @인증요청_목적 nvarchar(24),
    @인증요청_대상참조 nvarchar(180),
    @인증요청_직원 bigint,
    @인증요청_만료시각 datetime2(3),
    @인증요청_사용시각 datetime2(3),
    @인증요청_회수시각 datetime2(3),
    @인증요청_실패횟수 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @인증요청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @인증요청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @인증요청_요청키 IS NULL
        OR @인증요청_목적 IS NULL OR LEN(@인증요청_목적) = 0
        OR @인증요청_대상참조 IS NULL OR LEN(@인증요청_대상참조) = 0
        OR @인증요청_만료시각 IS NULL
        OR @인증요청_실패횟수 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-076'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @인증요청ID = ID
        FROM dbo.[인증요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @인증요청_요청키;
        IF @인증요청ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [목적],
                   [대상참조],
                   [직원],
                   [만료시각],
                   [사용시각],
                   [회수시각],
                   [실패횟수]
            FROM dbo.[인증요청] WHERE ID=@인증요청ID
            INTERSECT
            SELECT @인증요청_요청키,
                   @인증요청_목적,
                   @인증요청_대상참조,
                   @인증요청_직원,
                   @인증요청_만료시각,
                   @인증요청_사용시각,
                   @인증요청_회수시각,
                   @인증요청_실패횟수
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @인증요청ID = NULL;




        IF CASE WHEN (@인증요청_만료시각>@지금 AND @인증요청_사용시각 IS NULL AND @인증요청_회수시각 IS NULL) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 인증요청 반영
        SELECT @인증요청ID = ID
        FROM dbo.[인증요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @인증요청_요청키;
        IF @인증요청ID IS NULL
        BEGIN
            INSERT INTO dbo.[인증요청] (
                [요청키],
                [목적],
                [대상참조],
                [직원],
                [만료시각],
                [사용시각],
                [회수시각],
                [실패횟수]
            )
            VALUES (
                @인증요청_요청키,
                @인증요청_목적,
                @인증요청_대상참조,
                @인증요청_직원,
                @인증요청_만료시각,
                @인증요청_사용시각,
                @인증요청_회수시각,
                @인증요청_실패횟수
            );
            SET @인증요청ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [목적],
                   [대상참조],
                   [직원],
                   [만료시각],
                   [사용시각],
                   [회수시각],
                   [실패횟수]
            FROM dbo.[인증요청] WHERE ID=@인증요청ID
            INTERSECT
            SELECT @인증요청_요청키,
                   @인증요청_목적,
                   @인증요청_대상참조,
                   @인증요청_직원,
                   @인증요청_만료시각,
                   @인증요청_사용시각,
                   @인증요청_회수시각,
                   @인증요청_실패횟수
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @인증요청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-077 · 대상이 일치하고 유효한 초대만 소비한다. 승인 대기 직원을 만들고 생성 ID를 초대에 연결한다
CREATE OR ALTER PROCEDURE dbo.GL_P077_초대수락
    @실행주체 nvarchar(180),
    @인증요청_ID bigint,
    @인증요청_사용시각 datetime2(3),
    @인증요청_기대직원 bigint,
    @직원_로그인명 nvarchar(80),
    @직원_성명 nvarchar(160),
    @직원_연락처참조 nvarchar(180),
    @직원_담당업무 nvarchar(500),
    @직원_인증참조 nvarchar(180),
    @직원_상태 nvarchar(24),
    @직원_등록시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @인증요청ID bigint OUTPUT,
    @직원ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @인증요청ID = NULL;
    SET @직원ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @인증요청_ID IS NULL
        OR @직원_로그인명 IS NULL OR LEN(@직원_로그인명) = 0
        OR @직원_성명 IS NULL OR LEN(@직원_성명) = 0
        OR @직원_상태 IS NULL OR LEN(@직원_상태) = 0
        OR @직원_등록시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-077'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @직원ID = ID
        FROM dbo.[직원] WITH (UPDLOCK, HOLDLOCK)
        WHERE [로그인명] = @직원_로그인명;
        IF @직원ID IS NULL OR NOT EXISTS (
            SELECT [로그인명],
                   [성명],
                   [연락처참조],
                   [담당업무],
                   [인증참조],
                   [상태],
                   [등록시각]
            FROM dbo.[직원] WHERE ID=@직원ID
            INTERSECT
            SELECT @직원_로그인명,
                   @직원_성명,
                   @직원_연락처참조,
                   @직원_담당업무,
                   @직원_인증참조,
                   @직원_상태,
                   @직원_등록시각
        ) SET @일치 = 0;
        SELECT @인증요청ID = ID
        FROM dbo.[인증요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @인증요청_ID;
        IF @인증요청ID IS NULL OR NOT EXISTS (
            SELECT [사용시각],
                   [직원]
            FROM dbo.[인증요청] WHERE ID=@인증요청ID
            INTERSECT
            SELECT @인증요청_사용시각,
                   @직원ID
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @인증요청ID = NULL;
        SET @직원ID = NULL;




        IF CASE WHEN (@직원_상태=N'대기'
                AND @인증요청_사용시각 IS NOT NULL
                AND EXISTS(SELECT 1
                FROM dbo.인증요청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@인증요청_ID
                AND 목적=N'초대'
                AND 대상참조=@실행주체
                AND 직원 IS NULL
                AND 사용시각 IS NULL
                AND 회수시각 IS NULL
                AND 만료시각>@지금)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 직원 반영
        SELECT @직원ID = ID
        FROM dbo.[직원] WITH (UPDLOCK, HOLDLOCK)
        WHERE [로그인명] = @직원_로그인명;
        IF @직원ID IS NULL
        BEGIN
            INSERT INTO dbo.[직원] (
                [로그인명],
                [성명],
                [연락처참조],
                [담당업무],
                [인증참조],
                [상태],
                [등록시각]
            )
            VALUES (
                @직원_로그인명,
                @직원_성명,
                @직원_연락처참조,
                @직원_담당업무,
                @직원_인증참조,
                @직원_상태,
                @직원_등록시각
            );
            SET @직원ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [로그인명],
                   [성명],
                   [연락처참조],
                   [담당업무],
                   [인증참조],
                   [상태],
                   [등록시각]
            FROM dbo.[직원] WHERE ID=@직원ID
            INTERSECT
            SELECT @직원_로그인명,
                   @직원_성명,
                   @직원_연락처참조,
                   @직원_담당업무,
                   @직원_인증참조,
                   @직원_상태,
                   @직원_등록시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 인증요청 반영
        SELECT @인증요청ID = ID
        FROM dbo.[인증요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @인증요청_ID;
        IF @인증요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [사용시각],
                   [직원]
            FROM dbo.[인증요청] WHERE ID=@인증요청ID
            INTERSECT
            SELECT @인증요청_사용시각,
                   @직원ID
        )
        BEGIN
            UPDATE dbo.[인증요청]
            SET [사용시각] = @인증요청_사용시각,
                [직원] = @직원ID
            WHERE ID = @인증요청ID AND EXISTS (SELECT [직원] INTERSECT SELECT @인증요청_기대직원);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @인증요청ID = NULL;
        SET @직원ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-078 · 대기 직원의 승인 또는 반려와 심사 이력을 함께 기록한다. 별도 부여 전에는 권한을 열지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P078_직원심사
    @실행주체 nvarchar(180),
    @직원_ID bigint,
    @직원_상태 nvarchar(24),
    @직원_기대상태 nvarchar(24),
    @접근이력_사건키 uniqueidentifier,
    @접근이력_대상직원 bigint,
    @접근이력_처리자 bigint,
    @접근이력_행위 nvarchar(80),
    @접근이력_대상참조 nvarchar(180),
    @접근이력_결과 nvarchar(80),
    @접근이력_이전범위 nvarchar(500),
    @접근이력_이후범위 nvarchar(500),
    @접근이력_발생시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @직원ID bigint OUTPUT,
    @접근이력ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @직원ID = NULL;
    SET @접근이력ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @직원_ID IS NULL
        OR @직원_상태 IS NULL OR LEN(@직원_상태) = 0
        OR @직원_기대상태 IS NULL OR LEN(@직원_기대상태) = 0
        OR @접근이력_사건키 IS NULL
        OR @접근이력_행위 IS NULL OR LEN(@접근이력_행위) = 0
        OR @접근이력_대상참조 IS NULL OR LEN(@접근이력_대상참조) = 0
        OR @접근이력_결과 IS NULL OR LEN(@접근이력_결과) = 0
        OR @접근이력_발생시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-078'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @직원ID = ID
        FROM dbo.[직원] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @직원_ID;
        IF @직원ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[직원] WHERE ID=@직원ID
            INTERSECT
            SELECT @직원_상태
        ) SET @일치 = 0;
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL OR NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @직원ID = NULL;
        SET @접근이력ID = NULL;




        IF CASE WHEN (@직원_기대상태=N'대기'
                AND @직원_상태 IN(N'승인',N'반려')
                AND @접근이력_대상직원=@직원_ID) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 직원 반영
        SELECT @직원ID = ID
        FROM dbo.[직원] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @직원_ID;
        IF @직원ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[직원] WHERE ID=@직원ID
            INTERSECT
            SELECT @직원_상태
        )
        BEGIN
            UPDATE dbo.[직원]
            SET [상태] = @직원_상태
            WHERE ID = @직원ID AND EXISTS (SELECT [상태] INTERSECT SELECT @직원_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 접근이력 반영
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL
        BEGIN
            INSERT INTO dbo.[접근이력] (
                [사건키],
                [대상직원],
                [처리자],
                [행위],
                [대상참조],
                [결과],
                [이전범위],
                [이후범위],
                [발생시각]
            )
            VALUES (
                @접근이력_사건키,
                @접근이력_대상직원,
                @접근이력_처리자,
                @접근이력_행위,
                @접근이력_대상참조,
                @접근이력_결과,
                @접근이력_이전범위,
                @접근이력_이후범위,
                @접근이력_발생시각
            );
            SET @접근이력ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @직원ID = NULL;
        SET @접근이력ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-079 · 승인 직원의 역할 및 공통·채널 범위를 대조하고 변경 전후와 처리자를 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P079_역할범위부여
    @실행주체 nvarchar(180),
    @접근부여_직원 bigint,
    @접근부여_역할 nvarchar(80),
    @접근부여_범위 nvarchar(80),
    @접근부여_채널 bigint,
    @접근부여_허용여부 bit,
    @접근부여_변경시각 datetime2(3),
    @접근부여_기대채널 bigint,
    @접근부여_신규 bit,
    @접근이력_사건키 uniqueidentifier,
    @접근이력_대상직원 bigint,
    @접근이력_처리자 bigint,
    @접근이력_행위 nvarchar(80),
    @접근이력_대상참조 nvarchar(180),
    @접근이력_결과 nvarchar(80),
    @접근이력_이전범위 nvarchar(500),
    @접근이력_이후범위 nvarchar(500),
    @접근이력_발생시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @접근부여ID bigint OUTPUT,
    @접근이력ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @접근부여ID = NULL;
    SET @접근이력ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @접근부여_직원 IS NULL
        OR @접근부여_역할 IS NULL OR LEN(@접근부여_역할) = 0
        OR @접근부여_범위 IS NULL OR LEN(@접근부여_범위) = 0
        OR @접근부여_허용여부 IS NULL
        OR @접근부여_변경시각 IS NULL
        OR @접근부여_신규 IS NULL
        OR @접근이력_사건키 IS NULL
        OR @접근이력_행위 IS NULL OR LEN(@접근이력_행위) = 0
        OR @접근이력_대상참조 IS NULL OR LEN(@접근이력_대상참조) = 0
        OR @접근이력_결과 IS NULL OR LEN(@접근이력_결과) = 0
        OR @접근이력_발생시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-079'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @접근부여ID = ID
        FROM dbo.[접근부여] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @접근부여_직원 AND [역할] = @접근부여_역할 AND [범위] = @접근부여_범위;
        IF @접근부여ID IS NULL OR NOT EXISTS (
            SELECT [채널],
                   [허용여부],
                   [변경시각]
            FROM dbo.[접근부여] WHERE ID=@접근부여ID
            INTERSECT
            SELECT @접근부여_채널,
                   @접근부여_허용여부,
                   @접근부여_변경시각
        ) SET @일치 = 0;
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL OR NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @접근부여ID = NULL;
        SET @접근이력ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.직원 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@접근부여_직원
                AND 상태=N'승인')
                AND @접근이력_대상직원=@접근부여_직원) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 접근부여 반영
        SELECT @접근부여ID = ID
        FROM dbo.[접근부여] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @접근부여_직원 AND [역할] = @접근부여_역할 AND [범위] = @접근부여_범위;
        IF @접근부여ID IS NULL
        BEGIN
            IF @접근부여_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[접근부여] (
                [직원],
                [역할],
                [범위],
                [채널],
                [허용여부],
                [변경시각]
            )
            VALUES (
                @접근부여_직원,
                @접근부여_역할,
                @접근부여_범위,
                @접근부여_채널,
                @접근부여_허용여부,
                @접근부여_변경시각
            );
            SET @접근부여ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [채널],
                   [허용여부],
                   [변경시각]
            FROM dbo.[접근부여] WHERE ID=@접근부여ID
            INTERSECT
            SELECT @접근부여_채널,
                   @접근부여_허용여부,
                   @접근부여_변경시각
        )
        BEGIN
            IF @접근부여_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[접근부여]
            SET [채널] = @접근부여_채널,
                [허용여부] = @접근부여_허용여부,
                [변경시각] = @접근부여_변경시각
            WHERE ID = @접근부여ID AND EXISTS (SELECT [채널] INTERSECT SELECT @접근부여_기대채널);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 접근이력 반영
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL
        BEGIN
            INSERT INTO dbo.[접근이력] (
                [사건키],
                [대상직원],
                [처리자],
                [행위],
                [대상참조],
                [결과],
                [이전범위],
                [이후범위],
                [발생시각]
            )
            VALUES (
                @접근이력_사건키,
                @접근이력_대상직원,
                @접근이력_처리자,
                @접근이력_행위,
                @접근이력_대상참조,
                @접근이력_결과,
                @접근이력_이전범위,
                @접근이력_이후범위,
                @접근이력_발생시각
            );
            SET @접근이력ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @접근부여ID = NULL;
        SET @접근이력ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-080 · 현재 유효 세션의 본인에게 허용된 역할과 범위만 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P080_허용범위조회
    @실행주체 nvarchar(180),
    @현재세션 uniqueidentifier,
    @접근부여_직원 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @현재세션 IS NULL
        OR @접근부여_직원 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-080'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[직원],
               r.[역할],
               r.[범위],
               r.[채널],
               r.[허용여부],
               r.[변경시각]
        INTO #조회범위
        FROM dbo.[접근부여] AS r
        WHERE r.[직원] = @접근부여_직원
          AND (r.허용여부=1
                  AND r.직원=@본인
                  AND EXISTS (SELECT 1
                  FROM dbo.세션 s
                  JOIN dbo.직원 e ON e.ID=s.직원
                  WHERE s.직원=r.직원
                  AND s.세션참조=@현재세션
                  AND s.종료시각 IS NULL
                  AND s.만료시각>@지금
                  AND e.상태=N'승인'));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [직원],
               [역할],
               [범위],
               [채널],
               [허용여부],
               [변경시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-081 · 본인 검증에 성공한 승인 직원의 세션과 접속 결과를 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P081_로그인기록
    @실행주체 nvarchar(180),
    @세션_세션참조 uniqueidentifier,
    @세션_직원 bigint,
    @세션_시작시각 datetime2(3),
    @세션_만료시각 datetime2(3),
    @세션_종료시각 datetime2(3),
    @세션_추가인증시각 datetime2(3),
    @접근이력_사건키 uniqueidentifier,
    @접근이력_대상직원 bigint,
    @접근이력_처리자 bigint,
    @접근이력_행위 nvarchar(80),
    @접근이력_대상참조 nvarchar(180),
    @접근이력_결과 nvarchar(80),
    @접근이력_이전범위 nvarchar(500),
    @접근이력_이후범위 nvarchar(500),
    @접근이력_발생시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @세션ID bigint OUTPUT,
    @접근이력ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @세션ID = NULL;
    SET @접근이력ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @세션_세션참조 IS NULL
        OR @세션_직원 IS NULL
        OR @세션_시작시각 IS NULL
        OR @세션_만료시각 IS NULL
        OR @접근이력_사건키 IS NULL
        OR @접근이력_행위 IS NULL OR LEN(@접근이력_행위) = 0
        OR @접근이력_대상참조 IS NULL OR LEN(@접근이력_대상참조) = 0
        OR @접근이력_결과 IS NULL OR LEN(@접근이력_결과) = 0
        OR @접근이력_발생시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-081'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @세션ID = ID
        FROM dbo.[세션] WITH (UPDLOCK, HOLDLOCK)
        WHERE [세션참조] = @세션_세션참조;
        IF @세션ID IS NULL OR NOT EXISTS (
            SELECT [세션참조],
                   [직원],
                   [시작시각],
                   [만료시각],
                   [종료시각],
                   [추가인증시각]
            FROM dbo.[세션] WHERE ID=@세션ID
            INTERSECT
            SELECT @세션_세션참조,
                   @세션_직원,
                   @세션_시작시각,
                   @세션_만료시각,
                   @세션_종료시각,
                   @세션_추가인증시각
        ) SET @일치 = 0;
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL OR NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @세션ID = NULL;
        SET @접근이력ID = NULL;




        IF CASE WHEN (@세션_직원=@본인
                AND @세션_종료시각 IS NULL
                AND @세션_만료시각>@지금
                AND @세션_추가인증시각 IS NULL
                AND EXISTS(SELECT 1
                FROM dbo.직원 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@세션_직원
                AND 상태=N'승인')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 세션 반영
        SELECT @세션ID = ID
        FROM dbo.[세션] WITH (UPDLOCK, HOLDLOCK)
        WHERE [세션참조] = @세션_세션참조;
        IF @세션ID IS NULL
        BEGIN
            INSERT INTO dbo.[세션] (
                [세션참조],
                [직원],
                [시작시각],
                [만료시각],
                [종료시각],
                [추가인증시각]
            )
            VALUES (
                @세션_세션참조,
                @세션_직원,
                @세션_시작시각,
                @세션_만료시각,
                @세션_종료시각,
                @세션_추가인증시각
            );
            SET @세션ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [세션참조],
                   [직원],
                   [시작시각],
                   [만료시각],
                   [종료시각],
                   [추가인증시각]
            FROM dbo.[세션] WHERE ID=@세션ID
            INTERSECT
            SELECT @세션_세션참조,
                   @세션_직원,
                   @세션_시작시각,
                   @세션_만료시각,
                   @세션_종료시각,
                   @세션_추가인증시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 접근이력 반영
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL
        BEGIN
            INSERT INTO dbo.[접근이력] (
                [사건키],
                [대상직원],
                [처리자],
                [행위],
                [대상참조],
                [결과],
                [이전범위],
                [이후범위],
                [발생시각]
            )
            VALUES (
                @접근이력_사건키,
                @접근이력_대상직원,
                @접근이력_처리자,
                @접근이력_행위,
                @접근이력_대상참조,
                @접근이력_결과,
                @접근이력_이전범위,
                @접근이력_이후범위,
                @접근이력_발생시각
            );
            SET @접근이력ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @세션ID = NULL;
        SET @접근이력ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-082 · 접속 실패를 등록해 제한 근거로 사용한다. 인증 원문은 남기지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P082_인증실패기록
    @실행주체 nvarchar(180),
    @접근이력_사건키 uniqueidentifier,
    @접근이력_대상직원 bigint,
    @접근이력_처리자 bigint,
    @접근이력_행위 nvarchar(80),
    @접근이력_대상참조 nvarchar(180),
    @접근이력_결과 nvarchar(80),
    @접근이력_이전범위 nvarchar(500),
    @접근이력_이후범위 nvarchar(500),
    @접근이력_발생시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @접근이력ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @접근이력ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @접근이력_사건키 IS NULL
        OR @접근이력_행위 IS NULL OR LEN(@접근이력_행위) = 0
        OR @접근이력_대상참조 IS NULL OR LEN(@접근이력_대상참조) = 0
        OR @접근이력_결과 IS NULL OR LEN(@접근이력_결과) = 0
        OR @접근이력_발생시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-082'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL OR NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @접근이력ID = NULL;




        -- 접근이력 반영
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL
        BEGIN
            INSERT INTO dbo.[접근이력] (
                [사건키],
                [대상직원],
                [처리자],
                [행위],
                [대상참조],
                [결과],
                [이전범위],
                [이후범위],
                [발생시각]
            )
            VALUES (
                @접근이력_사건키,
                @접근이력_대상직원,
                @접근이력_처리자,
                @접근이력_행위,
                @접근이력_대상참조,
                @접근이력_결과,
                @접근이력_이전범위,
                @접근이력_이후범위,
                @접근이력_발생시각
            );
            SET @접근이력ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @접근이력ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-083 · 유효한 본인 인증과 현재 세션을 대조한 뒤 일회용 요청을 소비한다
CREATE OR ALTER PROCEDURE dbo.GL_P083_추가인증완료
    @실행주체 nvarchar(180),
    @인증요청_ID bigint,
    @인증요청_사용시각 datetime2(3),
    @인증요청_기대사용시각 datetime2(3),
    @세션_ID bigint,
    @세션_추가인증시각 datetime2(3),
    @세션_기대추가인증시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @인증요청ID bigint OUTPUT,
    @세션ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @인증요청ID = NULL;
    SET @세션ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @인증요청_ID IS NULL
        OR @세션_ID IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-083'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @인증요청ID = ID
        FROM dbo.[인증요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @인증요청_ID;
        IF @인증요청ID IS NULL OR NOT EXISTS (
            SELECT [사용시각]
            FROM dbo.[인증요청] WHERE ID=@인증요청ID
            INTERSECT
            SELECT @인증요청_사용시각
        ) SET @일치 = 0;
        SELECT @세션ID = ID
        FROM dbo.[세션] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @세션_ID;
        IF @세션ID IS NULL OR NOT EXISTS (
            SELECT [추가인증시각]
            FROM dbo.[세션] WHERE ID=@세션ID
            INTERSECT
            SELECT @세션_추가인증시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @인증요청ID = NULL;
        SET @세션ID = NULL;




        IF CASE WHEN (@인증요청_사용시각 IS NOT NULL
                AND EXISTS(SELECT 1
                FROM dbo.인증요청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@인증요청_ID
                AND 직원=@본인
                AND 사용시각 IS NULL
                AND 회수시각 IS NULL
                AND 만료시각>@지금)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.인증요청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@인증요청_ID
                AND 목적=N'추가인증')
                AND @세션_추가인증시각 IS NOT NULL
                AND EXISTS(SELECT 1
                FROM dbo.세션 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@세션_ID
                AND 직원=@본인
                AND 종료시각 IS NULL
                AND 만료시각>@지금)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 인증요청 반영
        SELECT @인증요청ID = ID
        FROM dbo.[인증요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @인증요청_ID;
        IF @인증요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [사용시각]
            FROM dbo.[인증요청] WHERE ID=@인증요청ID
            INTERSECT
            SELECT @인증요청_사용시각
        )
        BEGIN
            UPDATE dbo.[인증요청]
            SET [사용시각] = @인증요청_사용시각
            WHERE ID = @인증요청ID AND EXISTS (SELECT [사용시각] INTERSECT SELECT @인증요청_기대사용시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 세션 반영
        SELECT @세션ID = ID
        FROM dbo.[세션] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @세션_ID;
        IF @세션ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [추가인증시각]
            FROM dbo.[세션] WHERE ID=@세션ID
            INTERSECT
            SELECT @세션_추가인증시각
        )
        BEGIN
            UPDATE dbo.[세션]
            SET [추가인증시각] = @세션_추가인증시각
            WHERE ID = @세션ID AND EXISTS (SELECT [추가인증시각] INTERSECT SELECT @세션_기대추가인증시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @인증요청ID = NULL;
        SET @세션ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-084 · 확인 완료된 복구 요청을 사용 처리하고 인증 참조를 교체한다. 기존 인증 무효화는 인증 저장소에서 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P084_인증복구
    @실행주체 nvarchar(180),
    @인증요청_ID bigint,
    @인증요청_사용시각 datetime2(3),
    @인증요청_기대사용시각 datetime2(3),
    @직원_ID bigint,
    @직원_인증참조 nvarchar(180),
    @직원_기대인증참조 nvarchar(180),
    @접근이력_사건키 uniqueidentifier,
    @접근이력_대상직원 bigint,
    @접근이력_처리자 bigint,
    @접근이력_행위 nvarchar(80),
    @접근이력_대상참조 nvarchar(180),
    @접근이력_결과 nvarchar(80),
    @접근이력_이전범위 nvarchar(500),
    @접근이력_이후범위 nvarchar(500),
    @접근이력_발생시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @인증요청ID bigint OUTPUT,
    @직원ID bigint OUTPUT,
    @접근이력ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @인증요청ID = NULL;
    SET @직원ID = NULL;
    SET @접근이력ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @인증요청_ID IS NULL
        OR @직원_ID IS NULL
        OR @접근이력_사건키 IS NULL
        OR @접근이력_행위 IS NULL OR LEN(@접근이력_행위) = 0
        OR @접근이력_대상참조 IS NULL OR LEN(@접근이력_대상참조) = 0
        OR @접근이력_결과 IS NULL OR LEN(@접근이력_결과) = 0
        OR @접근이력_발생시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-084'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @인증요청ID = ID
        FROM dbo.[인증요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @인증요청_ID;
        IF @인증요청ID IS NULL OR NOT EXISTS (
            SELECT [사용시각]
            FROM dbo.[인증요청] WHERE ID=@인증요청ID
            INTERSECT
            SELECT @인증요청_사용시각
        ) SET @일치 = 0;
        SELECT @직원ID = ID
        FROM dbo.[직원] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @직원_ID;
        IF @직원ID IS NULL OR NOT EXISTS (
            SELECT [인증참조]
            FROM dbo.[직원] WHERE ID=@직원ID
            INTERSECT
            SELECT @직원_인증참조
        ) SET @일치 = 0;
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL OR NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @인증요청ID = NULL;
        SET @직원ID = NULL;
        SET @접근이력ID = NULL;




        IF CASE WHEN (@인증요청_사용시각 IS NOT NULL
                AND EXISTS(SELECT 1
                FROM dbo.인증요청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@인증요청_ID
                AND 직원=@본인
                AND 사용시각 IS NULL
                AND 회수시각 IS NULL
                AND 만료시각>@지금)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF CASE WHEN (@직원_ID=@본인
                AND @직원_인증참조 IS NOT NULL
                AND EXISTS(SELECT 1
                FROM dbo.인증요청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@인증요청_ID
                AND 목적=N'복구')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 인증요청 반영
        SELECT @인증요청ID = ID
        FROM dbo.[인증요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @인증요청_ID;
        IF @인증요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [사용시각]
            FROM dbo.[인증요청] WHERE ID=@인증요청ID
            INTERSECT
            SELECT @인증요청_사용시각
        )
        BEGIN
            UPDATE dbo.[인증요청]
            SET [사용시각] = @인증요청_사용시각
            WHERE ID = @인증요청ID AND EXISTS (SELECT [사용시각] INTERSECT SELECT @인증요청_기대사용시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 직원 반영
        SELECT @직원ID = ID
        FROM dbo.[직원] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @직원_ID;
        IF @직원ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [인증참조]
            FROM dbo.[직원] WHERE ID=@직원ID
            INTERSECT
            SELECT @직원_인증참조
        )
        BEGIN
            UPDATE dbo.[직원]
            SET [인증참조] = @직원_인증참조
            WHERE ID = @직원ID AND EXISTS (SELECT [인증참조] INTERSECT SELECT @직원_기대인증참조);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 접근이력 반영
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL
        BEGIN
            INSERT INTO dbo.[접근이력] (
                [사건키],
                [대상직원],
                [처리자],
                [행위],
                [대상참조],
                [결과],
                [이전범위],
                [이후범위],
                [발생시각]
            )
            VALUES (
                @접근이력_사건키,
                @접근이력_대상직원,
                @접근이력_처리자,
                @접근이력_행위,
                @접근이력_대상참조,
                @접근이력_결과,
                @접근이력_이전범위,
                @접근이력_이후범위,
                @접근이력_발생시각
            );
            SET @접근이력ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @인증요청ID = NULL;
        SET @직원ID = NULL;
        SET @접근이력ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-085 · 본인의 현재 세션만 종료한다. 이미 종료된 세션은 재사용하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P085_로그아웃
    @실행주체 nvarchar(180),
    @세션_ID bigint,
    @세션_종료시각 datetime2(3),
    @세션_기대종료시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @세션ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @세션ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @세션_ID IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-085'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @세션ID = ID
        FROM dbo.[세션] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @세션_ID;
        IF @세션ID IS NULL OR NOT EXISTS (
            SELECT [종료시각]
            FROM dbo.[세션] WHERE ID=@세션ID
            INTERSECT
            SELECT @세션_종료시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @세션ID = NULL;




        IF CASE WHEN (@세션_종료시각 IS NOT NULL
                AND EXISTS(SELECT 1
                FROM dbo.세션 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@세션_ID
                AND 직원=@본인
                AND 종료시각 IS NULL)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 세션 반영
        SELECT @세션ID = ID
        FROM dbo.[세션] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @세션_ID;
        IF @세션ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [종료시각]
            FROM dbo.[세션] WHERE ID=@세션ID
            INTERSECT
            SELECT @세션_종료시각
        )
        BEGIN
            UPDATE dbo.[세션]
            SET [종료시각] = @세션_종료시각
            WHERE ID = @세션ID AND EXISTS (SELECT [종료시각] INTERSECT SELECT @세션_기대종료시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @세션ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-086 · 직원을 중지하고 활성 세션 전부 종료 및 범위 전체 회수와 감사 기록을 함께 확정한다
CREATE OR ALTER PROCEDURE dbo.GL_P086_퇴사접근차단
    @실행주체 nvarchar(180),
    @직원_ID bigint,
    @직원_상태 nvarchar(24),
    @직원_기대상태 nvarchar(24),
    @접근이력_사건키 uniqueidentifier,
    @접근이력_대상직원 bigint,
    @접근이력_처리자 bigint,
    @접근이력_행위 nvarchar(80),
    @접근이력_대상참조 nvarchar(180),
    @접근이력_결과 nvarchar(80),
    @접근이력_이전범위 nvarchar(500),
    @접근이력_이후범위 nvarchar(500),
    @접근이력_발생시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @직원ID bigint OUTPUT,
    @접근이력ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @직원ID = NULL;
    SET @접근이력ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @직원_ID IS NULL
        OR @직원_상태 IS NULL OR LEN(@직원_상태) = 0
        OR @직원_기대상태 IS NULL OR LEN(@직원_기대상태) = 0
        OR @접근이력_사건키 IS NULL
        OR @접근이력_행위 IS NULL OR LEN(@접근이력_행위) = 0
        OR @접근이력_대상참조 IS NULL OR LEN(@접근이력_대상참조) = 0
        OR @접근이력_결과 IS NULL OR LEN(@접근이력_결과) = 0
        OR @접근이력_발생시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-086'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @직원ID = ID
        FROM dbo.[직원] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @직원_ID;
        IF @직원ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[직원] WHERE ID=@직원ID
            INTERSECT
            SELECT @직원_상태
        ) SET @일치 = 0;
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL OR NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @직원ID = NULL;
        SET @접근이력ID = NULL;




        IF CASE WHEN (@직원_상태=N'중지' AND @접근이력_대상직원=@직원_ID) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 직원 반영
        SELECT @직원ID = ID
        FROM dbo.[직원] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @직원_ID;
        IF @직원ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[직원] WHERE ID=@직원ID
            INTERSECT
            SELECT @직원_상태
        )
        BEGIN
            UPDATE dbo.[직원]
            SET [상태] = @직원_상태
            WHERE ID = @직원ID AND EXISTS (SELECT [상태] INTERSECT SELECT @직원_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        UPDATE dbo.[세션] SET 종료시각 = @지금 WHERE 직원=@직원_ID AND 종료시각 IS NULL;
        IF @@ROWCOUNT > 0 SET @변경 = 1;




        UPDATE dbo.[접근부여] SET 허용여부 = 0 WHERE 직원=@직원_ID AND 허용여부=1;
        IF @@ROWCOUNT > 0 SET @변경 = 1;




        -- 접근이력 반영
        SELECT @접근이력ID = ID
        FROM dbo.[접근이력] WITH (UPDLOCK, HOLDLOCK)
        WHERE [사건키] = @접근이력_사건키;
        IF @접근이력ID IS NULL
        BEGIN
            INSERT INTO dbo.[접근이력] (
                [사건키],
                [대상직원],
                [처리자],
                [행위],
                [대상참조],
                [결과],
                [이전범위],
                [이후범위],
                [발생시각]
            )
            VALUES (
                @접근이력_사건키,
                @접근이력_대상직원,
                @접근이력_처리자,
                @접근이력_행위,
                @접근이력_대상참조,
                @접근이력_결과,
                @접근이력_이전범위,
                @접근이력_이후범위,
                @접근이력_발생시각
            );
            SET @접근이력ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [사건키],
                   [대상직원],
                   [처리자],
                   [행위],
                   [대상참조],
                   [결과],
                   [이전범위],
                   [이후범위],
                   [발생시각]
            FROM dbo.[접근이력] WHERE ID=@접근이력ID
            INTERSECT
            SELECT @접근이력_사건키,
                   @접근이력_대상직원,
                   @접근이력_처리자,
                   @접근이력_행위,
                   @접근이력_대상참조,
                   @접근이력_결과,
                   @접근이력_이전범위,
                   @접근이력_이후범위,
                   @접근이력_발생시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @직원ID = NULL;
        SET @접근이력ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-087 · 허용된 계정별 접속·변경 결과를 발생시각으로 대조한다
CREATE OR ALTER PROCEDURE dbo.GL_P087_권한이력조회
    @실행주체 nvarchar(180),
    @접근이력_대상직원 bigint,
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @접근이력_대상직원 IS NULL
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-087'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[사건키],
               r.[대상직원],
               r.[처리자],
               r.[행위],
               r.[대상참조],
               r.[결과],
               r.[이전범위],
               r.[이후범위],
               r.[발생시각]
        INTO #조회범위
        FROM dbo.[접근이력] AS r
        WHERE r.[대상직원] = @접근이력_대상직원
          AND r.[발생시각] >= @시작
          AND r.[발생시각] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [사건키],
               [대상직원],
               [처리자],
               [행위],
               [대상참조],
               [결과],
               [이전범위],
               [이후범위],
               [발생시각]
        FROM #조회범위
        ORDER BY 발생시각 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-088 · 기한과 담당을 검증하고 미지정 건은 미배정으로 남긴다
CREATE OR ALTER PROCEDURE dbo.GL_P088_업무요청등록
    @실행주체 nvarchar(180),
    @업무요청_요청키 uniqueidentifier,
    @업무요청_요청자 bigint,
    @업무요청_담당자 bigint,
    @업무요청_제목 nvarchar(500),
    @업무요청_내용 nvarchar(max),
    @업무요청_기한 datetime2(3),
    @업무요청_상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @업무요청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @업무요청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @업무요청_요청키 IS NULL
        OR @업무요청_요청자 IS NULL
        OR @업무요청_제목 IS NULL OR LEN(@업무요청_제목) = 0
        OR @업무요청_내용 IS NULL OR LEN(@업무요청_내용) = 0
        OR @업무요청_기한 IS NULL
        OR @업무요청_상태 IS NULL OR LEN(@업무요청_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-088'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @업무요청_요청키;
        IF @업무요청ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [요청자],
                   [담당자],
                   [제목],
                   [내용],
                   [기한],
                   [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_요청키,
                   @업무요청_요청자,
                   @업무요청_담당자,
                   @업무요청_제목,
                   @업무요청_내용,
                   @업무요청_기한,
                   @업무요청_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @업무요청ID = NULL;




        IF CASE WHEN (@업무요청_요청자=@본인) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 업무요청 반영
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @업무요청_요청키;
        IF @업무요청ID IS NULL
        BEGIN
            INSERT INTO dbo.[업무요청] (
                [요청키],
                [요청자],
                [담당자],
                [제목],
                [내용],
                [기한],
                [상태]
            )
            VALUES (
                @업무요청_요청키,
                @업무요청_요청자,
                @업무요청_담당자,
                @업무요청_제목,
                @업무요청_내용,
                @업무요청_기한,
                @업무요청_상태
            );
            SET @업무요청ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [요청자],
                   [담당자],
                   [제목],
                   [내용],
                   [기한],
                   [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_요청키,
                   @업무요청_요청자,
                   @업무요청_담당자,
                   @업무요청_제목,
                   @업무요청_내용,
                   @업무요청_기한,
                   @업무요청_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @업무요청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-089 · 인계 시 변경 전 경과를 붙이고 담당자를 교체한다. 단순 댓글은 현재 상태를 유지한다
CREATE OR ALTER PROCEDURE dbo.GL_P089_업무인계
    @실행주체 nvarchar(180),
    @업무기록_업무 bigint,
    @업무기록_순번 int,
    @업무기록_작성자 bigint,
    @업무기록_구분 nvarchar(80),
    @업무기록_내용 nvarchar(max),
    @업무기록_기록시각 datetime2(3),
    @업무요청_ID bigint,
    @업무요청_담당자 bigint,
    @업무요청_상태 nvarchar(24),
    @업무요청_기대담당자 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @업무기록ID bigint OUTPUT,
    @업무요청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @업무기록ID = NULL;
    SET @업무요청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @업무기록_업무 IS NULL
        OR @업무기록_순번 IS NULL
        OR @업무기록_작성자 IS NULL
        OR @업무기록_구분 IS NULL OR LEN(@업무기록_구분) = 0
        OR @업무기록_내용 IS NULL OR LEN(@업무기록_내용) = 0
        OR @업무기록_기록시각 IS NULL
        OR @업무요청_ID IS NULL
        OR @업무요청_상태 IS NULL OR LEN(@업무요청_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-089'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @업무기록ID = ID
        FROM dbo.[업무기록] WITH (UPDLOCK, HOLDLOCK)
        WHERE [업무] = @업무기록_업무 AND [순번] = @업무기록_순번;
        IF @업무기록ID IS NULL OR NOT EXISTS (
            SELECT [업무],
                   [순번],
                   [작성자],
                   [구분],
                   [내용],
                   [기록시각]
            FROM dbo.[업무기록] WHERE ID=@업무기록ID
            INTERSECT
            SELECT @업무기록_업무,
                   @업무기록_순번,
                   @업무기록_작성자,
                   @업무기록_구분,
                   @업무기록_내용,
                   @업무기록_기록시각
        ) SET @일치 = 0;
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @업무요청_ID;
        IF @업무요청ID IS NULL OR NOT EXISTS (
            SELECT [담당자],
                   [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_담당자,
                   @업무요청_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @업무기록ID = NULL;
        SET @업무요청ID = NULL;




        IF CASE WHEN (@업무기록_업무=@업무요청_ID AND @업무기록_작성자=@본인) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 업무기록 반영
        SELECT @업무기록ID = ID
        FROM dbo.[업무기록] WITH (UPDLOCK, HOLDLOCK)
        WHERE [업무] = @업무기록_업무 AND [순번] = @업무기록_순번;
        IF @업무기록ID IS NULL
        BEGIN
            INSERT INTO dbo.[업무기록] ([업무], [순번], [작성자], [구분], [내용], [기록시각])
            VALUES (
                @업무기록_업무,
                @업무기록_순번,
                @업무기록_작성자,
                @업무기록_구분,
                @업무기록_내용,
                @업무기록_기록시각
            );
            SET @업무기록ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [업무],
                   [순번],
                   [작성자],
                   [구분],
                   [내용],
                   [기록시각]
            FROM dbo.[업무기록] WHERE ID=@업무기록ID
            INTERSECT
            SELECT @업무기록_업무,
                   @업무기록_순번,
                   @업무기록_작성자,
                   @업무기록_구분,
                   @업무기록_내용,
                   @업무기록_기록시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 업무요청 반영
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @업무요청_ID;
        IF @업무요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [담당자],
                   [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_담당자,
                   @업무요청_상태
        )
        BEGIN
            UPDATE dbo.[업무요청]
            SET [담당자] = @업무요청_담당자,
                [상태] = @업무요청_상태
            WHERE ID = @업무요청ID AND EXISTS (SELECT [담당자] INTERSECT SELECT @업무요청_기대담당자);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @업무기록ID = NULL;
        SET @업무요청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-090 · 본인의 담당 및 미배정 업무를 구분하고 기한을 표시한다
CREATE OR ALTER PROCEDURE dbo.GL_P090_담당업무조회
    @실행주체 nvarchar(180),
    @업무요청_담당자 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @업무요청_담당자 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-090'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[요청키],
               r.[요청자],
               r.[담당자],
               r.[제목],
               r.[내용],
               r.[기한],
               r.[상태]
        INTO #조회범위
        FROM dbo.[업무요청] AS r
        WHERE r.[담당자] = @업무요청_담당자
          AND (r.담당자=@본인);
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [요청키],
               [요청자],
               [담당자],
               [제목],
               [내용],
               [기한],
               [상태]
        FROM #조회범위
        ORDER BY 기한 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-091 · 유효한 저장 참조와 공개 범위를 확인해 불변 자료 판본을 만든다
CREATE OR ALTER PROCEDURE dbo.GL_P091_자료버전등록
    @실행주체 nvarchar(180),
    @자료판본_자료키 uniqueidentifier,
    @자료판본_판번호 int,
    @자료판본_구분 nvarchar(80),
    @자료판본_제목 nvarchar(500),
    @자료판본_보관참조 nvarchar(2048),
    @자료판본_형식 nvarchar(80),
    @자료판본_바이트수 bigint,
    @자료판본_공개범위 nvarchar(80),
    @자료판본_등록자 bigint,
    @자료판본_등록시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @자료판본ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @자료판본ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @자료판본_자료키 IS NULL
        OR @자료판본_판번호 IS NULL
        OR @자료판본_구분 IS NULL OR LEN(@자료판본_구분) = 0
        OR @자료판본_제목 IS NULL OR LEN(@자료판본_제목) = 0
        OR @자료판본_보관참조 IS NULL OR LEN(@자료판본_보관참조) = 0
        OR @자료판본_공개범위 IS NULL OR LEN(@자료판본_공개범위) = 0
        OR @자료판본_등록자 IS NULL
        OR @자료판본_등록시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-091'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @자료판본ID = ID
        FROM dbo.[자료판본] WITH (UPDLOCK, HOLDLOCK)
        WHERE [자료키] = @자료판본_자료키 AND [판번호] = @자료판본_판번호;
        IF @자료판본ID IS NULL OR NOT EXISTS (
            SELECT [자료키],
                   [판번호],
                   [구분],
                   [제목],
                   [보관참조],
                   [형식],
                   [바이트수],
                   [공개범위],
                   [등록자],
                   [등록시각]
            FROM dbo.[자료판본] WHERE ID=@자료판본ID
            INTERSECT
            SELECT @자료판본_자료키,
                   @자료판본_판번호,
                   @자료판본_구분,
                   @자료판본_제목,
                   @자료판본_보관참조,
                   @자료판본_형식,
                   @자료판본_바이트수,
                   @자료판본_공개범위,
                   @자료판본_등록자,
                   @자료판본_등록시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @자료판본ID = NULL;




        -- 자료판본 반영
        SELECT @자료판본ID = ID
        FROM dbo.[자료판본] WITH (UPDLOCK, HOLDLOCK)
        WHERE [자료키] = @자료판본_자료키 AND [판번호] = @자료판본_판번호;
        IF @자료판본ID IS NULL
        BEGIN
            INSERT INTO dbo.[자료판본] (
                [자료키],
                [판번호],
                [구분],
                [제목],
                [보관참조],
                [형식],
                [바이트수],
                [공개범위],
                [등록자],
                [등록시각]
            )
            VALUES (
                @자료판본_자료키,
                @자료판본_판번호,
                @자료판본_구분,
                @자료판본_제목,
                @자료판본_보관참조,
                @자료판본_형식,
                @자료판본_바이트수,
                @자료판본_공개범위,
                @자료판본_등록자,
                @자료판본_등록시각
            );
            SET @자료판본ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [자료키],
                   [판번호],
                   [구분],
                   [제목],
                   [보관참조],
                   [형식],
                   [바이트수],
                   [공개범위],
                   [등록자],
                   [등록시각]
            FROM dbo.[자료판본] WHERE ID=@자료판본ID
            INTERSECT
            SELECT @자료판본_자료키,
                   @자료판본_판번호,
                   @자료판본_구분,
                   @자료판본_제목,
                   @자료판본_보관참조,
                   @자료판본_형식,
                   @자료판본_바이트수,
                   @자료판본_공개범위,
                   @자료판본_등록자,
                   @자료판본_등록시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @자료판본ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-092 · 조회 허용 자료 중 자료키별 최신 배포본만 선택한다. 민감 원본 열람은 감사 후 별도 처리한다
CREATE OR ALTER PROCEDURE dbo.GL_P092_자료목록조회
    @실행주체 nvarchar(180),
    @자료판본_구분 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @자료판본_구분 IS NULL OR LEN(@자료판본_구분) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-092'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[자료키],
               r.[판번호],
               r.[구분],
               r.[제목],
               r.[형식],
               r.[바이트수],
               r.[공개범위],
               r.[등록자],
               r.[등록시각]
        INTO #조회범위
        FROM dbo.[자료판본] AS r
        WHERE r.[구분] = @자료판본_구분
          AND (NOT EXISTS (SELECT 1
                  FROM dbo.자료판본 v
                  WHERE v.자료키=r.자료키
                  AND v.판번호>r.판번호)
                  AND (r.등록자=@본인
                  OR r.공개범위 IN (N'공통',N'전직원')));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [자료키],
               [판번호],
               [구분],
               [제목],
               [형식],
               [바이트수],
               [공개범위],
               [등록자],
               [등록시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-093 · 사내 공지 판본과 본인별 최초 확인만 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P093_공지열람확정
    @실행주체 nvarchar(180),
    @공지확인_자료 bigint,
    @공지확인_직원 bigint,
    @공지확인_확인시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @공지확인ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @공지확인ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @공지확인_자료 IS NULL
        OR @공지확인_직원 IS NULL
        OR @공지확인_확인시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-093'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @공지확인ID = ID
        FROM dbo.[공지확인] WITH (UPDLOCK, HOLDLOCK)
        WHERE [자료] = @공지확인_자료 AND [직원] = @공지확인_직원;
        IF @공지확인ID IS NULL OR NOT EXISTS (
            SELECT [자료],
                   [직원],
                   [확인시각]
            FROM dbo.[공지확인] WHERE ID=@공지확인ID
            INTERSECT
            SELECT @공지확인_자료,
                   @공지확인_직원,
                   @공지확인_확인시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @공지확인ID = NULL;




        IF CASE WHEN (@공지확인_직원=@본인
                AND EXISTS(SELECT 1
                FROM dbo.자료판본 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@공지확인_자료
                AND 구분=N'공지')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 공지확인 반영
        SELECT @공지확인ID = ID
        FROM dbo.[공지확인] WITH (UPDLOCK, HOLDLOCK)
        WHERE [자료] = @공지확인_자료 AND [직원] = @공지확인_직원;
        IF @공지확인ID IS NULL
        BEGIN
            INSERT INTO dbo.[공지확인] ([자료], [직원], [확인시각])
            VALUES (@공지확인_자료, @공지확인_직원, @공지확인_확인시각);
            SET @공지확인ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [자료],
                   [직원],
                   [확인시각]
            FROM dbo.[공지확인] WHERE ID=@공지확인ID
            INTERSECT
            SELECT @공지확인_자료,
                   @공지확인_직원,
                   @공지확인_확인시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @공지확인ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-094 · 제출 자료의 결재자 목록을 1부터 연속된 순서로 모두 대기 등록한다
CREATE OR ALTER PROCEDURE dbo.GL_P094_순차결재신청
    @실행주체 nvarchar(180),
    @결재요청_자료 bigint,
    @결재요청_신청자 bigint,
    @결재요청_제출키 uniqueidentifier,
    @결재요청_제출시각 datetime2(3),
    @결재요청_상태 nvarchar(24),
    @결재단계목록 dbo.GL_결재단계목록 READONLY,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @결재요청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @결재요청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @결재요청_자료 IS NULL
        OR @결재요청_신청자 IS NULL
        OR @결재요청_제출키 IS NULL
        OR @결재요청_제출시각 IS NULL
        OR @결재요청_상태 IS NULL OR LEN(@결재요청_상태) = 0
        OR NOT EXISTS (SELECT 1 FROM @결재단계목록)
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-094'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        IF CASE WHEN ((SELECT COUNT_BIG(DISTINCT 순번)
                FROM @결재단계목록)=(SELECT COUNT_BIG(1)
                FROM @결재단계목록)
                AND (SELECT MIN(순번)
                FROM @결재단계목록)=1
                AND (SELECT MAX(순번)
                FROM @결재단계목록)=(SELECT COUNT_BIG(1)
                FROM @결재단계목록)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF CASE WHEN (@결재요청_신청자=@본인
                AND @결재요청_상태=N'진행'
                AND NOT EXISTS(SELECT 1
                FROM @결재단계목록
                WHERE 상태<>N'대기'
                OR 처리시각 IS NOT NULL
                OR 사유 IS NOT NULL)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 결재요청 반영
        SELECT @결재요청ID = ID
        FROM dbo.[결재요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [제출키] = @결재요청_제출키;
        IF @결재요청ID IS NULL
        BEGIN
            INSERT INTO dbo.[결재요청] ([자료], [신청자], [제출키], [제출시각], [상태])
            VALUES (@결재요청_자료, @결재요청_신청자, @결재요청_제출키, @결재요청_제출시각, @결재요청_상태);
            SET @결재요청ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [자료],
                   [신청자],
                   [제출키],
                   [제출시각],
                   [상태]
            FROM dbo.[결재요청] WHERE ID=@결재요청ID
            INTERSECT
            SELECT @결재요청_자료,
                   @결재요청_신청자,
                   @결재요청_제출키,
                   @결재요청_제출시각,
                   @결재요청_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        IF EXISTS (SELECT 1 FROM dbo.[결재단계] WITH (UPDLOCK, HOLDLOCK) WHERE 요청=@결재요청ID)
        BEGIN
            IF CASE WHEN ((SELECT COUNT_BIG(1)
                    FROM dbo.[결재단계]
                    WHERE 요청=@결재요청ID)=(SELECT COUNT_BIG(1)
                    FROM @결재단계목록)
                    AND NOT EXISTS (SELECT 순번, 결재자, 상태, 사유, 처리시각
                    FROM @결재단계목록
                    EXCEPT SELECT 순번, 결재자, 상태, 사유, 처리시각
                    FROM dbo.[결재단계]
                    WHERE 요청=@결재요청ID)) THEN 1 ELSE 0 END = 0
                THROW 51021, N'업무 조건 불일치', 1;
        END
        ELSE
        BEGIN
            INSERT INTO dbo.[결재단계] (요청, 순번, 결재자, 상태, 사유, 처리시각)
            SELECT @결재요청ID,
                   순번,
                   결재자,
                   상태,
                   사유,
                   처리시각
            FROM @결재단계목록;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @결재요청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-095 · 현재 순서의 결재자만 처리한다. 반려 시 사유 필수, 마지막 승인에만 완료하며 그 외는 진행을 유지한다
CREATE OR ALTER PROCEDURE dbo.GL_P095_결재단계처리
    @실행주체 nvarchar(180),
    @결재단계_ID bigint,
    @결재단계_상태 nvarchar(24),
    @결재단계_사유 nvarchar(max),
    @결재단계_처리시각 datetime2(3),
    @결재단계_기대상태 nvarchar(24),
    @결재요청_ID bigint,
    @결재요청_상태 nvarchar(24),
    @결재요청_기대상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @결재단계ID bigint OUTPUT,
    @결재요청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @결재단계ID = NULL;
    SET @결재요청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @결재단계_ID IS NULL
        OR @결재단계_상태 IS NULL OR LEN(@결재단계_상태) = 0
        OR @결재단계_기대상태 IS NULL OR LEN(@결재단계_기대상태) = 0
        OR @결재요청_ID IS NULL
        OR @결재요청_상태 IS NULL OR LEN(@결재요청_상태) = 0
        OR @결재요청_기대상태 IS NULL OR LEN(@결재요청_기대상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-095'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @결재단계ID = ID
        FROM dbo.[결재단계] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @결재단계_ID;
        IF @결재단계ID IS NULL OR NOT EXISTS (
            SELECT [상태],
                   [사유],
                   [처리시각]
            FROM dbo.[결재단계] WHERE ID=@결재단계ID
            INTERSECT
            SELECT @결재단계_상태,
                   @결재단계_사유,
                   @결재단계_처리시각
        ) SET @일치 = 0;
        SELECT @결재요청ID = ID
        FROM dbo.[결재요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @결재요청_ID;
        IF @결재요청ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[결재요청] WHERE ID=@결재요청ID
            INTERSECT
            SELECT @결재요청_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @결재단계ID = NULL;
        SET @결재요청ID = NULL;




        IF CASE WHEN (@결재단계_기대상태=N'대기'
                AND @결재요청_기대상태=N'진행'
                AND @결재단계_처리시각 IS NOT NULL
                AND EXISTS(SELECT 1
                FROM dbo.결재단계 d WITH (UPDLOCK, HOLDLOCK)
                WHERE d.ID=@결재단계_ID
                AND d.요청=@결재요청_ID
                AND d.결재자=@본인
                AND NOT EXISTS(SELECT 1
                FROM dbo.결재단계 z WITH (UPDLOCK, HOLDLOCK)
                WHERE z.요청=d.요청
                AND z.순번<d.순번
                AND z.상태<>N'승인')
                AND ((@결재단계_상태=N'반려'
                AND @결재단계_사유 IS NOT NULL
                AND @결재요청_상태=N'반려')
                OR (@결재단계_상태=N'승인'
                AND @결재요청_상태=CASE WHEN EXISTS(SELECT 1
                FROM dbo.결재단계 z WITH (UPDLOCK, HOLDLOCK)
                WHERE z.요청=d.요청
                AND z.순번>d.순번) THEN N'진행' ELSE N'완료' END)))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 결재단계 반영
        SELECT @결재단계ID = ID
        FROM dbo.[결재단계] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @결재단계_ID;
        IF @결재단계ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태],
                   [사유],
                   [처리시각]
            FROM dbo.[결재단계] WHERE ID=@결재단계ID
            INTERSECT
            SELECT @결재단계_상태,
                   @결재단계_사유,
                   @결재단계_처리시각
        )
        BEGIN
            UPDATE dbo.[결재단계]
            SET [상태] = @결재단계_상태,
                [사유] = @결재단계_사유,
                [처리시각] = @결재단계_처리시각
            WHERE ID = @결재단계ID AND EXISTS (SELECT [상태] INTERSECT SELECT @결재단계_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 결재요청 반영
        SELECT @결재요청ID = ID
        FROM dbo.[결재요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @결재요청_ID;
        IF @결재요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[결재요청] WHERE ID=@결재요청ID
            INTERSECT
            SELECT @결재요청_상태
        )
        BEGIN
            UPDATE dbo.[결재요청]
            SET [상태] = @결재요청_상태
            WHERE ID = @결재요청ID AND EXISTS (SELECT [상태] INTERSECT SELECT @결재요청_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @결재단계ID = NULL;
        SET @결재요청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-096 · 요청별 전체 단계를 순번으로 확인하고 중간 승인과 최종 승인을 구분한다
CREATE OR ALTER PROCEDURE dbo.GL_P096_결재경과조회
    @실행주체 nvarchar(180),
    @결재단계_요청 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @결재단계_요청 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-096'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[요청],
               r.[순번],
               r.[결재자],
               r.[상태],
               r.[사유],
               r.[처리시각]
        INTO #조회범위
        FROM dbo.[결재단계] AS r
        WHERE r.[요청] = @결재단계_요청;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [요청],
               [순번],
               [결재자],
               [상태],
               [사유],
               [처리시각]
        FROM #조회범위
        ORDER BY 순번 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-097 · 채널과 진행자를 확인한다. 같은 장소의 활성 일정이 새 시작보다 늦게 끝나고 새 종료보다 일찍 시작하면 충돌로 거절한다
CREATE OR ALTER PROCEDURE dbo.GL_P097_제작일정저장
    @실행주체 nvarchar(180),
    @일정_일정키 uniqueidentifier,
    @일정_구분 nvarchar(80),
    @일정_등록자 bigint,
    @일정_진행자 bigint,
    @일정_채널 bigint,
    @일정_방송 bigint,
    @일정_계약 bigint,
    @일정_장소 nvarchar(80),
    @일정_시작시각 datetime2(3),
    @일정_종료시각 datetime2(3),
    @일정_상태 nvarchar(24),
    @일정_기대구분 nvarchar(80),
    @일정_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @일정ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @일정ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @일정_일정키 IS NULL
        OR @일정_구분 IS NULL OR LEN(@일정_구분) = 0
        OR @일정_등록자 IS NULL
        OR @일정_시작시각 IS NULL
        OR @일정_종료시각 IS NULL
        OR @일정_상태 IS NULL OR LEN(@일정_상태) = 0
        OR @일정_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-097'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @일정ID = ID
        FROM dbo.[일정] WITH (UPDLOCK, HOLDLOCK)
        WHERE [일정키] = @일정_일정키;
        IF @일정ID IS NULL OR NOT EXISTS (
            SELECT [구분],
                   [등록자],
                   [진행자],
                   [채널],
                   [방송],
                   [계약],
                   [장소],
                   [시작시각],
                   [종료시각],
                   [상태]
            FROM dbo.[일정] WHERE ID=@일정ID
            INTERSECT
            SELECT @일정_구분,
                   @일정_등록자,
                   @일정_진행자,
                   @일정_채널,
                   @일정_방송,
                   @일정_계약,
                   @일정_장소,
                   @일정_시작시각,
                   @일정_종료시각,
                   @일정_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @일정ID = NULL;




        IF CASE WHEN (@일정_상태=N'취소'
                OR @일정_장소 IS NULL
                OR NOT EXISTS(SELECT 1
                FROM dbo.일정 WITH (UPDLOCK, HOLDLOCK)
                WHERE 장소=@일정_장소
                AND 일정키<>@일정_일정키
                AND 상태<>N'취소'
                AND 시작시각<@일정_종료시각
                AND 종료시각>@일정_시작시각)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 일정 반영
        SELECT @일정ID = ID
        FROM dbo.[일정] WITH (UPDLOCK, HOLDLOCK)
        WHERE [일정키] = @일정_일정키;
        IF @일정ID IS NULL
        BEGIN
            IF @일정_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[일정] (
                [일정키],
                [구분],
                [등록자],
                [진행자],
                [채널],
                [방송],
                [계약],
                [장소],
                [시작시각],
                [종료시각],
                [상태]
            )
            VALUES (
                @일정_일정키,
                @일정_구분,
                @일정_등록자,
                @일정_진행자,
                @일정_채널,
                @일정_방송,
                @일정_계약,
                @일정_장소,
                @일정_시작시각,
                @일정_종료시각,
                @일정_상태
            );
            SET @일정ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [구분],
                   [등록자],
                   [진행자],
                   [채널],
                   [방송],
                   [계약],
                   [장소],
                   [시작시각],
                   [종료시각],
                   [상태]
            FROM dbo.[일정] WHERE ID=@일정ID
            INTERSECT
            SELECT @일정_구분,
                   @일정_등록자,
                   @일정_진행자,
                   @일정_채널,
                   @일정_방송,
                   @일정_계약,
                   @일정_장소,
                   @일정_시작시각,
                   @일정_종료시각,
                   @일정_상태
        )
        BEGIN
            IF @일정_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[일정]
            SET [구분] = @일정_구분,
                [등록자] = @일정_등록자,
                [진행자] = @일정_진행자,
                [채널] = @일정_채널,
                [방송] = @일정_방송,
                [계약] = @일정_계약,
                [장소] = @일정_장소,
                [시작시각] = @일정_시작시각,
                [종료시각] = @일정_종료시각,
                [상태] = @일정_상태
            WHERE ID = @일정ID AND EXISTS (SELECT [구분] INTERSECT SELECT @일정_기대구분);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @일정ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-098 · 팀에 공유된 일정만 반환한다. 취소 상태는 예약 충돌에서 제외한다
CREATE OR ALTER PROCEDURE dbo.GL_P098_팀일정조회
    @실행주체 nvarchar(180),
    @일정_구분 nvarchar(80),
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @일정_구분 IS NULL OR LEN(@일정_구분) = 0
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-098'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[일정키],
               r.[구분],
               r.[등록자],
               r.[진행자],
               r.[채널],
               r.[방송],
               r.[계약],
               r.[장소],
               r.[시작시각],
               r.[종료시각],
               r.[상태]
        INTO #조회범위
        FROM dbo.[일정] AS r
        WHERE r.[구분] = @일정_구분
          AND r.[시작시각] >= @시작
          AND r.[시작시각] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [일정키],
               [구분],
               [등록자],
               [진행자],
               [채널],
               [방송],
               [계약],
               [장소],
               [시작시각],
               [종료시각],
               [상태]
        FROM #조회범위
        ORDER BY 시작시각 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-099 · 달력별 결과를 남긴다. 동기화 실패로 원 일정을 삭제하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P099_외부일정결과
    @실행주체 nvarchar(180),
    @일정동기화_일정 bigint,
    @일정동기화_달력키 nvarchar(80),
    @일정동기화_외부키 nvarchar(180),
    @일정동기화_마지막확인 datetime2(3),
    @일정동기화_상태 nvarchar(24),
    @일정동기화_사유 nvarchar(max),
    @일정동기화_기대외부키 nvarchar(180),
    @일정동기화_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @일정동기화ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @일정동기화ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @일정동기화_일정 IS NULL
        OR @일정동기화_달력키 IS NULL OR LEN(@일정동기화_달력키) = 0
        OR @일정동기화_상태 IS NULL OR LEN(@일정동기화_상태) = 0
        OR @일정동기화_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-099'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @일정동기화ID = ID
        FROM dbo.[일정동기화] WITH (UPDLOCK, HOLDLOCK)
        WHERE [일정] = @일정동기화_일정 AND [달력키] = @일정동기화_달력키;
        IF @일정동기화ID IS NULL OR NOT EXISTS (
            SELECT [외부키],
                   [마지막확인],
                   [상태],
                   [사유]
            FROM dbo.[일정동기화] WHERE ID=@일정동기화ID
            INTERSECT
            SELECT @일정동기화_외부키,
                   @일정동기화_마지막확인,
                   @일정동기화_상태,
                   @일정동기화_사유
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @일정동기화ID = NULL;




        -- 일정동기화 반영
        SELECT @일정동기화ID = ID
        FROM dbo.[일정동기화] WITH (UPDLOCK, HOLDLOCK)
        WHERE [일정] = @일정동기화_일정 AND [달력키] = @일정동기화_달력키;
        IF @일정동기화ID IS NULL
        BEGIN
            IF @일정동기화_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[일정동기화] (
                [일정],
                [달력키],
                [외부키],
                [마지막확인],
                [상태],
                [사유]
            )
            VALUES (
                @일정동기화_일정,
                @일정동기화_달력키,
                @일정동기화_외부키,
                @일정동기화_마지막확인,
                @일정동기화_상태,
                @일정동기화_사유
            );
            SET @일정동기화ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [외부키],
                   [마지막확인],
                   [상태],
                   [사유]
            FROM dbo.[일정동기화] WHERE ID=@일정동기화ID
            INTERSECT
            SELECT @일정동기화_외부키,
                   @일정동기화_마지막확인,
                   @일정동기화_상태,
                   @일정동기화_사유
        )
        BEGIN
            IF @일정동기화_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[일정동기화]
            SET [외부키] = @일정동기화_외부키,
                [마지막확인] = @일정동기화_마지막확인,
                [상태] = @일정동기화_상태,
                [사유] = @일정동기화_사유
            WHERE ID = @일정동기화ID AND EXISTS (SELECT [외부키] INTERSECT SELECT @일정동기화_기대외부키);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @일정동기화ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-100 · 방송별 순서에 자료를 연결하고 열람을 확인한 항목만 완료한다
CREATE OR ALTER PROCEDURE dbo.GL_P100_진행표반영
    @실행주체 nvarchar(180),
    @진행항목_일정 bigint,
    @진행항목_구분 nvarchar(80),
    @진행항목_순번 int,
    @진행항목_내용 nvarchar(500),
    @진행항목_자료 bigint,
    @진행항목_완료여부 bit,
    @진행항목_기대내용 nvarchar(500),
    @진행항목_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @진행항목ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @진행항목ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @진행항목_일정 IS NULL
        OR @진행항목_구분 IS NULL OR LEN(@진행항목_구분) = 0
        OR @진행항목_순번 IS NULL
        OR @진행항목_내용 IS NULL OR LEN(@진행항목_내용) = 0
        OR @진행항목_완료여부 IS NULL
        OR @진행항목_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-100'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @진행항목ID = ID
        FROM dbo.[진행항목] WITH (UPDLOCK, HOLDLOCK)
        WHERE [일정] = @진행항목_일정 AND [구분] = @진행항목_구분 AND [순번] = @진행항목_순번;
        IF @진행항목ID IS NULL OR NOT EXISTS (
            SELECT [내용],
                   [자료],
                   [완료여부]
            FROM dbo.[진행항목] WHERE ID=@진행항목ID
            INTERSECT
            SELECT @진행항목_내용,
                   @진행항목_자료,
                   @진행항목_완료여부
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @진행항목ID = NULL;




        -- 진행항목 반영
        SELECT @진행항목ID = ID
        FROM dbo.[진행항목] WITH (UPDLOCK, HOLDLOCK)
        WHERE [일정] = @진행항목_일정 AND [구분] = @진행항목_구분 AND [순번] = @진행항목_순번;
        IF @진행항목ID IS NULL
        BEGIN
            IF @진행항목_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[진행항목] ([일정], [구분], [순번], [내용], [자료], [완료여부])
            VALUES (
                @진행항목_일정,
                @진행항목_구분,
                @진행항목_순번,
                @진행항목_내용,
                @진행항목_자료,
                @진행항목_완료여부
            );
            SET @진행항목ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [내용],
                   [자료],
                   [완료여부]
            FROM dbo.[진행항목] WHERE ID=@진행항목ID
            INTERSECT
            SELECT @진행항목_내용,
                   @진행항목_자료,
                   @진행항목_완료여부
        )
        BEGIN
            IF @진행항목_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[진행항목]
            SET [내용] = @진행항목_내용,
                [자료] = @진행항목_자료,
                [완료여부] = @진행항목_완료여부
            WHERE ID = @진행항목ID AND EXISTS (SELECT [내용] INTERSECT SELECT @진행항목_기대내용);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @진행항목ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-101 · 배정 업무의 원본과 대본을 연결하고 납기와 발행 예정일을 구별한다
CREATE OR ALTER PROCEDURE dbo.GL_P101_영상기획등록
    @실행주체 nvarchar(180),
    @영상_업무 bigint,
    @영상_기획자 bigint,
    @영상_목적 nvarchar(max),
    @영상_원본 bigint,
    @영상_대본 bigint,
    @영상_제작시작 datetime2(3),
    @영상_납기 datetime2(3),
    @영상_게시예정 datetime2(3),
    @영상_편집완료 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @영상ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @영상ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @영상_업무 IS NULL
        OR @영상_기획자 IS NULL
        OR @영상_목적 IS NULL OR LEN(@영상_목적) = 0
        OR @영상_원본 IS NULL
        OR @영상_대본 IS NULL
        OR @영상_제작시작 IS NULL
        OR @영상_납기 IS NULL
        OR @영상_게시예정 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-101'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @영상ID = ID
        FROM dbo.[영상] WITH (UPDLOCK, HOLDLOCK)
        WHERE [업무] = @영상_업무;
        IF @영상ID IS NULL OR NOT EXISTS (
            SELECT [업무],
                   [기획자],
                   [목적],
                   [원본],
                   [대본],
                   [제작시작],
                   [납기],
                   [게시예정],
                   [편집완료]
            FROM dbo.[영상] WHERE ID=@영상ID
            INTERSECT
            SELECT @영상_업무,
                   @영상_기획자,
                   @영상_목적,
                   @영상_원본,
                   @영상_대본,
                   @영상_제작시작,
                   @영상_납기,
                   @영상_게시예정,
                   @영상_편집완료
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @영상ID = NULL;




        -- 영상 반영
        SELECT @영상ID = ID
        FROM dbo.[영상] WITH (UPDLOCK, HOLDLOCK)
        WHERE [업무] = @영상_업무;
        IF @영상ID IS NULL
        BEGIN
            INSERT INTO dbo.[영상] (
                [업무],
                [기획자],
                [목적],
                [원본],
                [대본],
                [제작시작],
                [납기],
                [게시예정],
                [편집완료]
            )
            VALUES (
                @영상_업무,
                @영상_기획자,
                @영상_목적,
                @영상_원본,
                @영상_대본,
                @영상_제작시작,
                @영상_납기,
                @영상_게시예정,
                @영상_편집완료
            );
            SET @영상ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [업무],
                   [기획자],
                   [목적],
                   [원본],
                   [대본],
                   [제작시작],
                   [납기],
                   [게시예정],
                   [편집완료]
            FROM dbo.[영상] WHERE ID=@영상ID
            INTERSECT
            SELECT @영상_업무,
                   @영상_기획자,
                   @영상_목적,
                   @영상_원본,
                   @영상_대본,
                   @영상_제작시작,
                   @영상_납기,
                   @영상_게시예정,
                   @영상_편집완료
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @영상ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-102 · 영상과 업무를 맞추고 새 버전 및 썸네일을 등록한다. 새 편집본을 요청에 연결하고 검수 대기로 전환한다
CREATE OR ALTER PROCEDURE dbo.GL_P102_편집검수제출
    @실행주체 nvarchar(180),
    @편집본_영상 bigint,
    @편집본_판번호 int,
    @편집본_파일 bigint,
    @편집본_썸네일 bigint,
    @편집본_제출자 bigint,
    @편집본_제출시각 datetime2(3),
    @검수요청_요청키 uniqueidentifier,
    @검수요청_업무 bigint,
    @검수요청_자료 bigint,
    @검수요청_검토자 bigint,
    @검수요청_요청시각 datetime2(3),
    @검수요청_결과 nvarchar(24),
    @검수요청_사유 nvarchar(max),
    @검수요청_처리시각 datetime2(3),
    @업무요청_ID bigint,
    @업무요청_상태 nvarchar(24),
    @업무요청_기대상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @편집본ID bigint OUTPUT,
    @검수요청ID bigint OUTPUT,
    @업무요청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @편집본ID = NULL;
    SET @검수요청ID = NULL;
    SET @업무요청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @편집본_영상 IS NULL
        OR @편집본_판번호 IS NULL
        OR @편집본_파일 IS NULL
        OR @편집본_썸네일 IS NULL
        OR @편집본_제출자 IS NULL
        OR @편집본_제출시각 IS NULL
        OR @검수요청_요청키 IS NULL
        OR @검수요청_업무 IS NULL
        OR @검수요청_검토자 IS NULL
        OR @검수요청_요청시각 IS NULL
        OR @검수요청_결과 IS NULL OR LEN(@검수요청_결과) = 0
        OR @업무요청_ID IS NULL
        OR @업무요청_상태 IS NULL OR LEN(@업무요청_상태) = 0
        OR @업무요청_기대상태 IS NULL OR LEN(@업무요청_기대상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-102'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @편집본ID = ID
        FROM dbo.[편집본] WITH (UPDLOCK, HOLDLOCK)
        WHERE [영상] = @편집본_영상 AND [판번호] = @편집본_판번호;
        IF @편집본ID IS NULL OR NOT EXISTS (
            SELECT [영상],
                   [판번호],
                   [파일],
                   [썸네일],
                   [제출자],
                   [제출시각]
            FROM dbo.[편집본] WHERE ID=@편집본ID
            INTERSECT
            SELECT @편집본_영상,
                   @편집본_판번호,
                   @편집본_파일,
                   @편집본_썸네일,
                   @편집본_제출자,
                   @편집본_제출시각
        ) SET @일치 = 0;
        SELECT @검수요청ID = ID
        FROM dbo.[검수요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @검수요청_요청키;
        IF @검수요청ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [업무],
                   [편집본],
                   [자료],
                   [검토자],
                   [요청시각],
                   [결과],
                   [사유],
                   [처리시각]
            FROM dbo.[검수요청] WHERE ID=@검수요청ID
            INTERSECT
            SELECT @검수요청_요청키,
                   @검수요청_업무,
                   @편집본ID,
                   @검수요청_자료,
                   @검수요청_검토자,
                   @검수요청_요청시각,
                   @검수요청_결과,
                   @검수요청_사유,
                   @검수요청_처리시각
        ) SET @일치 = 0;
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @업무요청_ID;
        IF @업무요청ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @편집본ID = NULL;
        SET @검수요청ID = NULL;
        SET @업무요청ID = NULL;




        IF CASE WHEN (@검수요청_업무=@업무요청_ID AND @검수요청_결과=N'대기' AND @업무요청_상태=N'검수') THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF CASE WHEN (@검수요청_자료 IS NULL
                AND EXISTS(SELECT 1
                FROM dbo.영상 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@편집본_영상
                AND 업무=@업무요청_ID)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 편집본 반영
        SELECT @편집본ID = ID
        FROM dbo.[편집본] WITH (UPDLOCK, HOLDLOCK)
        WHERE [영상] = @편집본_영상 AND [판번호] = @편집본_판번호;
        IF @편집본ID IS NULL
        BEGIN
            INSERT INTO dbo.[편집본] (
                [영상],
                [판번호],
                [파일],
                [썸네일],
                [제출자],
                [제출시각]
            )
            VALUES (
                @편집본_영상,
                @편집본_판번호,
                @편집본_파일,
                @편집본_썸네일,
                @편집본_제출자,
                @편집본_제출시각
            );
            SET @편집본ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [영상],
                   [판번호],
                   [파일],
                   [썸네일],
                   [제출자],
                   [제출시각]
            FROM dbo.[편집본] WHERE ID=@편집본ID
            INTERSECT
            SELECT @편집본_영상,
                   @편집본_판번호,
                   @편집본_파일,
                   @편집본_썸네일,
                   @편집본_제출자,
                   @편집본_제출시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 검수요청 반영
        SELECT @검수요청ID = ID
        FROM dbo.[검수요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @검수요청_요청키;
        IF @검수요청ID IS NULL
        BEGIN
            INSERT INTO dbo.[검수요청] (
                [요청키],
                [업무],
                [편집본],
                [자료],
                [검토자],
                [요청시각],
                [결과],
                [사유],
                [처리시각]
            )
            VALUES (
                @검수요청_요청키,
                @검수요청_업무,
                @편집본ID,
                @검수요청_자료,
                @검수요청_검토자,
                @검수요청_요청시각,
                @검수요청_결과,
                @검수요청_사유,
                @검수요청_처리시각
            );
            SET @검수요청ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [업무],
                   [편집본],
                   [자료],
                   [검토자],
                   [요청시각],
                   [결과],
                   [사유],
                   [처리시각]
            FROM dbo.[검수요청] WHERE ID=@검수요청ID
            INTERSECT
            SELECT @검수요청_요청키,
                   @검수요청_업무,
                   @편집본ID,
                   @검수요청_자료,
                   @검수요청_검토자,
                   @검수요청_요청시각,
                   @검수요청_결과,
                   @검수요청_사유,
                   @검수요청_처리시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 업무요청 반영
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @업무요청_ID;
        IF @업무요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_상태
        )
        BEGIN
            UPDATE dbo.[업무요청]
            SET [상태] = @업무요청_상태
            WHERE ID = @업무요청ID AND EXISTS (SELECT [상태] INTERSECT SELECT @업무요청_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @편집본ID = NULL;
        SET @검수요청ID = NULL;
        SET @업무요청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-103 · 자료 판본만 지정하고 편집본은 비워 둔다. 담당 검토자에게 전달할 대기 요청을 만든다
CREATE OR ALTER PROCEDURE dbo.GL_P103_일반검수신청
    @실행주체 nvarchar(180),
    @검수요청_요청키 uniqueidentifier,
    @검수요청_업무 bigint,
    @검수요청_편집본 bigint,
    @검수요청_자료 bigint,
    @검수요청_검토자 bigint,
    @검수요청_요청시각 datetime2(3),
    @검수요청_결과 nvarchar(24),
    @검수요청_사유 nvarchar(max),
    @검수요청_처리시각 datetime2(3),
    @업무요청_ID bigint,
    @업무요청_상태 nvarchar(24),
    @업무요청_기대상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @검수요청ID bigint OUTPUT,
    @업무요청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @검수요청ID = NULL;
    SET @업무요청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @검수요청_요청키 IS NULL
        OR @검수요청_업무 IS NULL
        OR @검수요청_검토자 IS NULL
        OR @검수요청_요청시각 IS NULL
        OR @검수요청_결과 IS NULL OR LEN(@검수요청_결과) = 0
        OR @업무요청_ID IS NULL
        OR @업무요청_상태 IS NULL OR LEN(@업무요청_상태) = 0
        OR @업무요청_기대상태 IS NULL OR LEN(@업무요청_기대상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-103'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @검수요청ID = ID
        FROM dbo.[검수요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @검수요청_요청키;
        IF @검수요청ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [업무],
                   [편집본],
                   [자료],
                   [검토자],
                   [요청시각],
                   [결과],
                   [사유],
                   [처리시각]
            FROM dbo.[검수요청] WHERE ID=@검수요청ID
            INTERSECT
            SELECT @검수요청_요청키,
                   @검수요청_업무,
                   @검수요청_편집본,
                   @검수요청_자료,
                   @검수요청_검토자,
                   @검수요청_요청시각,
                   @검수요청_결과,
                   @검수요청_사유,
                   @검수요청_처리시각
        ) SET @일치 = 0;
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @업무요청_ID;
        IF @업무요청ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @검수요청ID = NULL;
        SET @업무요청ID = NULL;




        IF CASE WHEN (@검수요청_업무=@업무요청_ID AND @검수요청_결과=N'대기' AND @업무요청_상태=N'검수') THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        IF CASE WHEN (@검수요청_편집본 IS NULL AND @검수요청_자료 IS NOT NULL) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 검수요청 반영
        SELECT @검수요청ID = ID
        FROM dbo.[검수요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @검수요청_요청키;
        IF @검수요청ID IS NULL
        BEGIN
            INSERT INTO dbo.[검수요청] (
                [요청키],
                [업무],
                [편집본],
                [자료],
                [검토자],
                [요청시각],
                [결과],
                [사유],
                [처리시각]
            )
            VALUES (
                @검수요청_요청키,
                @검수요청_업무,
                @검수요청_편집본,
                @검수요청_자료,
                @검수요청_검토자,
                @검수요청_요청시각,
                @검수요청_결과,
                @검수요청_사유,
                @검수요청_처리시각
            );
            SET @검수요청ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [업무],
                   [편집본],
                   [자료],
                   [검토자],
                   [요청시각],
                   [결과],
                   [사유],
                   [처리시각]
            FROM dbo.[검수요청] WHERE ID=@검수요청ID
            INTERSECT
            SELECT @검수요청_요청키,
                   @검수요청_업무,
                   @검수요청_편집본,
                   @검수요청_자료,
                   @검수요청_검토자,
                   @검수요청_요청시각,
                   @검수요청_결과,
                   @검수요청_사유,
                   @검수요청_처리시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 업무요청 반영
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @업무요청_ID;
        IF @업무요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_상태
        )
        BEGIN
            UPDATE dbo.[업무요청]
            SET [상태] = @업무요청_상태
            WHERE ID = @업무요청ID AND EXISTS (SELECT [상태] INTERSECT SELECT @업무요청_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @검수요청ID = NULL;
        SET @업무요청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-104 · 지정 검토자의 대기 요청만 조회하고 요청한 자료 또는 편집본을 식별한다
CREATE OR ALTER PROCEDURE dbo.GL_P104_검수대기조회
    @실행주체 nvarchar(180),
    @검수요청_검토자 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @검수요청_검토자 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-104'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[요청키],
               r.[업무],
               r.[편집본],
               r.[자료],
               r.[검토자],
               r.[요청시각],
               r.[결과],
               r.[사유],
               r.[처리시각]
        INTO #조회범위
        FROM dbo.[검수요청] AS r
        WHERE r.[검토자] = @검수요청_검토자
          AND (r.검토자=@본인 AND r.결과=N'대기');
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [요청키],
               [업무],
               [편집본],
               [자료],
               [검토자],
               [요청시각],
               [결과],
               [사유],
               [처리시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-105 · 요청 버전과 검토자 일치를 확인한다. 승인 시 완료, 반려 시 사유와 함께 진행 상태로 변경한다
CREATE OR ALTER PROCEDURE dbo.GL_P105_버전검수결정
    @실행주체 nvarchar(180),
    @검수요청_ID bigint,
    @검수요청_결과 nvarchar(24),
    @검수요청_사유 nvarchar(max),
    @검수요청_처리시각 datetime2(3),
    @검수요청_기대결과 nvarchar(24),
    @업무요청_ID bigint,
    @업무요청_상태 nvarchar(24),
    @업무요청_기대상태 nvarchar(24),
    @변경감사_요청키 uniqueidentifier,
    @변경감사_대상종류 nvarchar(80),
    @변경감사_대상참조 nvarchar(180),
    @변경감사_이전판본 nvarchar(180),
    @변경감사_이후판본 nvarchar(180),
    @변경감사_처리자 bigint,
    @변경감사_사유 nvarchar(max),
    @변경감사_시각 datetime2(3),
    @변경감사_결과 nvarchar(80),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @검수요청ID bigint OUTPUT,
    @업무요청ID bigint OUTPUT,
    @변경감사ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @검수요청ID = NULL;
    SET @업무요청ID = NULL;
    SET @변경감사ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @검수요청_ID IS NULL
        OR @검수요청_결과 IS NULL OR LEN(@검수요청_결과) = 0
        OR @검수요청_기대결과 IS NULL OR LEN(@검수요청_기대결과) = 0
        OR @업무요청_ID IS NULL
        OR @업무요청_상태 IS NULL OR LEN(@업무요청_상태) = 0
        OR @업무요청_기대상태 IS NULL OR LEN(@업무요청_기대상태) = 0
        OR @변경감사_요청키 IS NULL
        OR @변경감사_대상종류 IS NULL OR LEN(@변경감사_대상종류) = 0
        OR @변경감사_대상참조 IS NULL OR LEN(@변경감사_대상참조) = 0
        OR @변경감사_처리자 IS NULL
        OR @변경감사_사유 IS NULL OR LEN(@변경감사_사유) = 0
        OR @변경감사_시각 IS NULL
        OR @변경감사_결과 IS NULL OR LEN(@변경감사_결과) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-105'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @검수요청ID = ID
        FROM dbo.[검수요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @검수요청_ID;
        IF @검수요청ID IS NULL OR NOT EXISTS (
            SELECT [결과],
                   [사유],
                   [처리시각]
            FROM dbo.[검수요청] WHERE ID=@검수요청ID
            INTERSECT
            SELECT @검수요청_결과,
                   @검수요청_사유,
                   @검수요청_처리시각
        ) SET @일치 = 0;
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @업무요청_ID;
        IF @업무요청ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_상태
        ) SET @일치 = 0;
        SELECT @변경감사ID = ID
        FROM dbo.[변경감사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @변경감사_요청키;
        IF @변경감사ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [대상종류],
                   [대상참조],
                   [이전판본],
                   [이후판본],
                   [처리자],
                   [사유],
                   [시각],
                   [결과]
            FROM dbo.[변경감사] WHERE ID=@변경감사ID
            INTERSECT
            SELECT @변경감사_요청키,
                   @변경감사_대상종류,
                   @변경감사_대상참조,
                   @변경감사_이전판본,
                   @변경감사_이후판본,
                   @변경감사_처리자,
                   @변경감사_사유,
                   @변경감사_시각,
                   @변경감사_결과
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @검수요청ID = NULL;
        SET @업무요청ID = NULL;
        SET @변경감사ID = NULL;




        IF CASE WHEN (@검수요청_기대결과=N'대기'
                AND EXISTS(SELECT 1
                FROM dbo.검수요청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@검수요청_ID
                AND 검토자=@본인
                AND 업무=@업무요청_ID)
                AND ((@검수요청_결과=N'승인'
                AND @업무요청_상태=N'완료')
                OR (@검수요청_결과=N'반려'
                AND @검수요청_사유 IS NOT NULL
                AND @업무요청_상태=N'진행'))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 검수요청 반영
        SELECT @검수요청ID = ID
        FROM dbo.[검수요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @검수요청_ID;
        IF @검수요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [결과],
                   [사유],
                   [처리시각]
            FROM dbo.[검수요청] WHERE ID=@검수요청ID
            INTERSECT
            SELECT @검수요청_결과,
                   @검수요청_사유,
                   @검수요청_처리시각
        )
        BEGIN
            UPDATE dbo.[검수요청]
            SET [결과] = @검수요청_결과,
                [사유] = @검수요청_사유,
                [처리시각] = @검수요청_처리시각
            WHERE ID = @검수요청ID AND EXISTS (SELECT [결과] INTERSECT SELECT @검수요청_기대결과);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 업무요청 반영
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @업무요청_ID;
        IF @업무요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_상태
        )
        BEGIN
            UPDATE dbo.[업무요청]
            SET [상태] = @업무요청_상태
            WHERE ID = @업무요청ID AND EXISTS (SELECT [상태] INTERSECT SELECT @업무요청_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 변경감사 반영
        SELECT @변경감사ID = ID
        FROM dbo.[변경감사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @변경감사_요청키;
        IF @변경감사ID IS NULL
        BEGIN
            INSERT INTO dbo.[변경감사] (
                [요청키],
                [대상종류],
                [대상참조],
                [이전판본],
                [이후판본],
                [처리자],
                [사유],
                [시각],
                [결과]
            )
            VALUES (
                @변경감사_요청키,
                @변경감사_대상종류,
                @변경감사_대상참조,
                @변경감사_이전판본,
                @변경감사_이후판본,
                @변경감사_처리자,
                @변경감사_사유,
                @변경감사_시각,
                @변경감사_결과
            );
            SET @변경감사ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [대상종류],
                   [대상참조],
                   [이전판본],
                   [이후판본],
                   [처리자],
                   [사유],
                   [시각],
                   [결과]
            FROM dbo.[변경감사] WHERE ID=@변경감사ID
            INTERSECT
            SELECT @변경감사_요청키,
                   @변경감사_대상종류,
                   @변경감사_대상참조,
                   @변경감사_이전판본,
                   @변경감사_이후판본,
                   @변경감사_처리자,
                   @변경감사_사유,
                   @변경감사_시각,
                   @변경감사_결과
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @검수요청ID = NULL;
        SET @업무요청ID = NULL;
        SET @변경감사ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-106 · 검수한 영상의 위치와 수정 의견을 기록하고 같은 영상의 반영본만 연결한다
CREATE OR ALTER PROCEDURE dbo.GL_P106_시점의견저장
    @실행주체 nvarchar(180),
    @수정의견_검수 bigint,
    @수정의견_순번 int,
    @수정의견_위치밀리초 bigint,
    @수정의견_의견 nvarchar(max),
    @수정의견_반영본 bigint,
    @수정의견_기대위치밀리초 bigint,
    @수정의견_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @수정의견ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @수정의견ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수정의견_검수 IS NULL
        OR @수정의견_순번 IS NULL
        OR @수정의견_위치밀리초 IS NULL
        OR @수정의견_의견 IS NULL OR LEN(@수정의견_의견) = 0
        OR @수정의견_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-106'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @수정의견ID = ID
        FROM dbo.[수정의견] WITH (UPDLOCK, HOLDLOCK)
        WHERE [검수] = @수정의견_검수 AND [순번] = @수정의견_순번;
        IF @수정의견ID IS NULL OR NOT EXISTS (
            SELECT [위치밀리초],
                   [의견],
                   [반영본]
            FROM dbo.[수정의견] WHERE ID=@수정의견ID
            INTERSECT
            SELECT @수정의견_위치밀리초,
                   @수정의견_의견,
                   @수정의견_반영본
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @수정의견ID = NULL;




        IF CASE WHEN (@수정의견_반영본 IS NULL
                OR EXISTS(SELECT 1
                FROM dbo.검수요청 g WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.편집본 v WITH (UPDLOCK, HOLDLOCK) ON v.ID=g.편집본
                JOIN dbo.편집본 z WITH (UPDLOCK, HOLDLOCK) ON z.영상=v.영상
                WHERE g.ID=@수정의견_검수
                AND z.ID=@수정의견_반영본)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 수정의견 반영
        SELECT @수정의견ID = ID
        FROM dbo.[수정의견] WITH (UPDLOCK, HOLDLOCK)
        WHERE [검수] = @수정의견_검수 AND [순번] = @수정의견_순번;
        IF @수정의견ID IS NULL
        BEGIN
            IF @수정의견_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[수정의견] ([검수], [순번], [위치밀리초], [의견], [반영본])
            VALUES (@수정의견_검수, @수정의견_순번, @수정의견_위치밀리초, @수정의견_의견, @수정의견_반영본);
            SET @수정의견ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [위치밀리초],
                   [의견],
                   [반영본]
            FROM dbo.[수정의견] WHERE ID=@수정의견ID
            INTERSECT
            SELECT @수정의견_위치밀리초,
                   @수정의견_의견,
                   @수정의견_반영본
        )
        BEGIN
            IF @수정의견_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[수정의견]
            SET [위치밀리초] = @수정의견_위치밀리초,
                [의견] = @수정의견_의견,
                [반영본] = @수정의견_반영본
            WHERE ID = @수정의견ID AND EXISTS (SELECT [위치밀리초] INTERSECT SELECT @수정의견_기대위치밀리초);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @수정의견ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-107 · 승인된 검수건에 한해 실제 채널 게시키·주소·발행시각을 연결한다
CREATE OR ALTER PROCEDURE dbo.GL_P107_실제게시연결
    @실행주체 nvarchar(180),
    @영상게시_검수 bigint,
    @영상게시_채널 bigint,
    @영상게시_게시키 nvarchar(180),
    @영상게시_주소 nvarchar(2048),
    @영상게시_발행시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @영상게시ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @영상게시ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @영상게시_검수 IS NULL
        OR @영상게시_채널 IS NULL
        OR @영상게시_게시키 IS NULL OR LEN(@영상게시_게시키) = 0
        OR @영상게시_주소 IS NULL OR LEN(@영상게시_주소) = 0
        OR @영상게시_발행시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-107'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @영상게시ID = ID
        FROM dbo.[영상게시] WITH (UPDLOCK, HOLDLOCK)
        WHERE [채널] = @영상게시_채널 AND [게시키] = @영상게시_게시키;
        IF @영상게시ID IS NULL OR NOT EXISTS (
            SELECT [검수],
                   [채널],
                   [게시키],
                   [주소],
                   [발행시각]
            FROM dbo.[영상게시] WHERE ID=@영상게시ID
            INTERSECT
            SELECT @영상게시_검수,
                   @영상게시_채널,
                   @영상게시_게시키,
                   @영상게시_주소,
                   @영상게시_발행시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @영상게시ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.검수요청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@영상게시_검수
                AND 결과=N'승인'
                AND 편집본 IS NOT NULL)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 영상게시 반영
        SELECT @영상게시ID = ID
        FROM dbo.[영상게시] WITH (UPDLOCK, HOLDLOCK)
        WHERE [채널] = @영상게시_채널 AND [게시키] = @영상게시_게시키;
        IF @영상게시ID IS NULL
        BEGIN
            INSERT INTO dbo.[영상게시] ([검수], [채널], [게시키], [주소], [발행시각])
            VALUES (@영상게시_검수, @영상게시_채널, @영상게시_게시키, @영상게시_주소, @영상게시_발행시각);
            SET @영상게시ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [검수],
                   [채널],
                   [게시키],
                   [주소],
                   [발행시각]
            FROM dbo.[영상게시] WHERE ID=@영상게시ID
            INTERSECT
            SELECT @영상게시_검수,
                   @영상게시_채널,
                   @영상게시_게시키,
                   @영상게시_주소,
                   @영상게시_발행시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @영상게시ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-108 · 원본의 후보 구간을 검증해 별도 업무를 만들고 새 업무 ID에 연결한다
CREATE OR ALTER PROCEDURE dbo.GL_P108_쇼츠의뢰
    @실행주체 nvarchar(180),
    @업무요청_요청키 uniqueidentifier,
    @업무요청_요청자 bigint,
    @업무요청_담당자 bigint,
    @업무요청_제목 nvarchar(500),
    @업무요청_내용 nvarchar(max),
    @업무요청_기한 datetime2(3),
    @업무요청_상태 nvarchar(24),
    @쇼츠구간_영상 bigint,
    @쇼츠구간_시작밀리초 bigint,
    @쇼츠구간_종료밀리초 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @업무요청ID bigint OUTPUT,
    @쇼츠구간ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @업무요청ID = NULL;
    SET @쇼츠구간ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @업무요청_요청키 IS NULL
        OR @업무요청_요청자 IS NULL
        OR @업무요청_제목 IS NULL OR LEN(@업무요청_제목) = 0
        OR @업무요청_내용 IS NULL OR LEN(@업무요청_내용) = 0
        OR @업무요청_기한 IS NULL
        OR @업무요청_상태 IS NULL OR LEN(@업무요청_상태) = 0
        OR @쇼츠구간_영상 IS NULL
        OR @쇼츠구간_시작밀리초 IS NULL
        OR @쇼츠구간_종료밀리초 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-108'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @업무요청_요청키;
        IF @업무요청ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [요청자],
                   [담당자],
                   [제목],
                   [내용],
                   [기한],
                   [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_요청키,
                   @업무요청_요청자,
                   @업무요청_담당자,
                   @업무요청_제목,
                   @업무요청_내용,
                   @업무요청_기한,
                   @업무요청_상태
        ) SET @일치 = 0;
        SELECT @쇼츠구간ID = ID
        FROM dbo.[쇼츠구간] WITH (UPDLOCK, HOLDLOCK)
        WHERE [업무] = @업무요청ID AND [시작밀리초] = @쇼츠구간_시작밀리초;
        IF @쇼츠구간ID IS NULL OR NOT EXISTS (
            SELECT [영상],
                   [업무],
                   [시작밀리초],
                   [종료밀리초]
            FROM dbo.[쇼츠구간] WHERE ID=@쇼츠구간ID
            INTERSECT
            SELECT @쇼츠구간_영상,
                   @업무요청ID,
                   @쇼츠구간_시작밀리초,
                   @쇼츠구간_종료밀리초
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @업무요청ID = NULL;
        SET @쇼츠구간ID = NULL;




        -- 업무요청 반영
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @업무요청_요청키;
        IF @업무요청ID IS NULL
        BEGIN
            INSERT INTO dbo.[업무요청] (
                [요청키],
                [요청자],
                [담당자],
                [제목],
                [내용],
                [기한],
                [상태]
            )
            VALUES (
                @업무요청_요청키,
                @업무요청_요청자,
                @업무요청_담당자,
                @업무요청_제목,
                @업무요청_내용,
                @업무요청_기한,
                @업무요청_상태
            );
            SET @업무요청ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [요청자],
                   [담당자],
                   [제목],
                   [내용],
                   [기한],
                   [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_요청키,
                   @업무요청_요청자,
                   @업무요청_담당자,
                   @업무요청_제목,
                   @업무요청_내용,
                   @업무요청_기한,
                   @업무요청_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 쇼츠구간 반영
        SELECT @쇼츠구간ID = ID
        FROM dbo.[쇼츠구간] WITH (UPDLOCK, HOLDLOCK)
        WHERE [업무] = @업무요청ID AND [시작밀리초] = @쇼츠구간_시작밀리초;
        IF @쇼츠구간ID IS NULL
        BEGIN
            INSERT INTO dbo.[쇼츠구간] ([영상], [업무], [시작밀리초], [종료밀리초])
            VALUES (@쇼츠구간_영상, @업무요청ID, @쇼츠구간_시작밀리초, @쇼츠구간_종료밀리초);
            SET @쇼츠구간ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [영상],
                   [업무],
                   [시작밀리초],
                   [종료밀리초]
            FROM dbo.[쇼츠구간] WHERE ID=@쇼츠구간ID
            INTERSECT
            SELECT @쇼츠구간_영상,
                   @업무요청ID,
                   @쇼츠구간_시작밀리초,
                   @쇼츠구간_종료밀리초
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @업무요청ID = NULL;
        SET @쇼츠구간ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-109 · 본인 지출의 금액과 증빙을 대조한다. 미첨부는 보완 상태로 둔다
CREATE OR ALTER PROCEDURE dbo.GL_P109_지출제출
    @실행주체 nvarchar(180),
    @지출_제출키 uniqueidentifier,
    @지출_신청자 bigint,
    @지출_지출일 date,
    @지출_금액 decimal(19,4),
    @지출_통화 nvarchar(80),
    @지출_증빙 bigint,
    @지출_예산 bigint,
    @지출_구독 bigint,
    @지출_상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @지출ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @지출ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @지출_제출키 IS NULL
        OR @지출_신청자 IS NULL
        OR @지출_지출일 IS NULL
        OR @지출_금액 IS NULL
        OR @지출_통화 IS NULL OR LEN(@지출_통화) = 0
        OR @지출_상태 IS NULL OR LEN(@지출_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-109'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @지출ID = ID
        FROM dbo.[지출] WITH (UPDLOCK, HOLDLOCK)
        WHERE [제출키] = @지출_제출키;
        IF @지출ID IS NULL OR NOT EXISTS (
            SELECT [제출키],
                   [신청자],
                   [지출일],
                   [금액],
                   [통화],
                   [증빙],
                   [예산],
                   [구독],
                   [상태]
            FROM dbo.[지출] WHERE ID=@지출ID
            INTERSECT
            SELECT @지출_제출키,
                   @지출_신청자,
                   @지출_지출일,
                   @지출_금액,
                   @지출_통화,
                   @지출_증빙,
                   @지출_예산,
                   @지출_구독,
                   @지출_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @지출ID = NULL;




        IF CASE WHEN (@지출_신청자=@본인
                AND @지출_상태=CASE WHEN @지출_증빙 IS NULL THEN N'보완' ELSE N'신청' END) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 지출 반영
        SELECT @지출ID = ID
        FROM dbo.[지출] WITH (UPDLOCK, HOLDLOCK)
        WHERE [제출키] = @지출_제출키;
        IF @지출ID IS NULL
        BEGIN
            INSERT INTO dbo.[지출] (
                [제출키],
                [신청자],
                [지출일],
                [금액],
                [통화],
                [증빙],
                [예산],
                [구독],
                [상태]
            )
            VALUES (
                @지출_제출키,
                @지출_신청자,
                @지출_지출일,
                @지출_금액,
                @지출_통화,
                @지출_증빙,
                @지출_예산,
                @지출_구독,
                @지출_상태
            );
            SET @지출ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [제출키],
                   [신청자],
                   [지출일],
                   [금액],
                   [통화],
                   [증빙],
                   [예산],
                   [구독],
                   [상태]
            FROM dbo.[지출] WHERE ID=@지출ID
            INTERSECT
            SELECT @지출_제출키,
                   @지출_신청자,
                   @지출_지출일,
                   @지출_금액,
                   @지출_통화,
                   @지출_증빙,
                   @지출_예산,
                   @지출_구독,
                   @지출_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @지출ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-110 · 신청자 본인만 보완 상태에 증빙을 교체하고 신청으로 돌린다
CREATE OR ALTER PROCEDURE dbo.GL_P110_지출보완
    @실행주체 nvarchar(180),
    @지출_ID bigint,
    @지출_증빙 bigint,
    @지출_상태 nvarchar(24),
    @지출_기대증빙 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @지출ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @지출ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @지출_ID IS NULL
        OR @지출_상태 IS NULL OR LEN(@지출_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-110'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @지출ID = ID
        FROM dbo.[지출] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @지출_ID;
        IF @지출ID IS NULL OR NOT EXISTS (
            SELECT [상태],
                   [증빙]
            FROM dbo.[지출] WHERE ID=@지출ID
            INTERSECT
            SELECT @지출_상태,
                   @지출_증빙
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @지출ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.지출 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@지출_ID
                AND 상태=N'보완')
                AND @지출_상태=N'신청'
                AND @지출_증빙 IS NOT NULL
                AND EXISTS(SELECT 1
                FROM dbo.지출 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@지출_ID
                AND 신청자=@본인)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 지출 반영
        SELECT @지출ID = ID
        FROM dbo.[지출] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @지출_ID;
        IF @지출ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태],
                   [증빙]
            FROM dbo.[지출] WHERE ID=@지출ID
            INTERSECT
            SELECT @지출_상태,
                   @지출_증빙
        )
        BEGIN
            UPDATE dbo.[지출]
            SET [상태] = @지출_상태,
                [증빙] = @지출_증빙
            WHERE ID = @지출ID AND EXISTS (SELECT [증빙] INTERSECT SELECT @지출_기대증빙);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @지출ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-111 · 승인은 현 증빙을 고정하고 보완은 사유를 요구한다. 지급 완료는 별도로 판단한다
CREATE OR ALTER PROCEDURE dbo.GL_P111_지출심사확정
    @실행주체 nvarchar(180),
    @지출심사_지출 bigint,
    @지출심사_순번 int,
    @지출심사_증빙 bigint,
    @지출심사_심사자 bigint,
    @지출심사_심사시각 datetime2(3),
    @지출심사_결정 nvarchar(24),
    @지출심사_사유 nvarchar(max),
    @지출_ID bigint,
    @지출_상태 nvarchar(24),
    @지출_기대상태 nvarchar(24),
    @변경감사_요청키 uniqueidentifier,
    @변경감사_대상종류 nvarchar(80),
    @변경감사_대상참조 nvarchar(180),
    @변경감사_이전판본 nvarchar(180),
    @변경감사_이후판본 nvarchar(180),
    @변경감사_처리자 bigint,
    @변경감사_사유 nvarchar(max),
    @변경감사_시각 datetime2(3),
    @변경감사_결과 nvarchar(80),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @지출심사ID bigint OUTPUT,
    @지출ID bigint OUTPUT,
    @변경감사ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @지출심사ID = NULL;
    SET @지출ID = NULL;
    SET @변경감사ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @지출심사_지출 IS NULL
        OR @지출심사_순번 IS NULL
        OR @지출심사_심사자 IS NULL
        OR @지출심사_심사시각 IS NULL
        OR @지출심사_결정 IS NULL OR LEN(@지출심사_결정) = 0
        OR @지출_ID IS NULL
        OR @지출_상태 IS NULL OR LEN(@지출_상태) = 0
        OR @지출_기대상태 IS NULL OR LEN(@지출_기대상태) = 0
        OR @변경감사_요청키 IS NULL
        OR @변경감사_대상종류 IS NULL OR LEN(@변경감사_대상종류) = 0
        OR @변경감사_대상참조 IS NULL OR LEN(@변경감사_대상참조) = 0
        OR @변경감사_처리자 IS NULL
        OR @변경감사_사유 IS NULL OR LEN(@변경감사_사유) = 0
        OR @변경감사_시각 IS NULL
        OR @변경감사_결과 IS NULL OR LEN(@변경감사_결과) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-111'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @지출심사ID = ID
        FROM dbo.[지출심사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [지출] = @지출심사_지출 AND [순번] = @지출심사_순번;
        IF @지출심사ID IS NULL OR NOT EXISTS (
            SELECT [지출],
                   [순번],
                   [증빙],
                   [심사자],
                   [심사시각],
                   [결정],
                   [사유]
            FROM dbo.[지출심사] WHERE ID=@지출심사ID
            INTERSECT
            SELECT @지출심사_지출,
                   @지출심사_순번,
                   @지출심사_증빙,
                   @지출심사_심사자,
                   @지출심사_심사시각,
                   @지출심사_결정,
                   @지출심사_사유
        ) SET @일치 = 0;
        SELECT @지출ID = ID
        FROM dbo.[지출] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @지출_ID;
        IF @지출ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[지출] WHERE ID=@지출ID
            INTERSECT
            SELECT @지출_상태
        ) SET @일치 = 0;
        SELECT @변경감사ID = ID
        FROM dbo.[변경감사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @변경감사_요청키;
        IF @변경감사ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [대상종류],
                   [대상참조],
                   [이전판본],
                   [이후판본],
                   [처리자],
                   [사유],
                   [시각],
                   [결과]
            FROM dbo.[변경감사] WHERE ID=@변경감사ID
            INTERSECT
            SELECT @변경감사_요청키,
                   @변경감사_대상종류,
                   @변경감사_대상참조,
                   @변경감사_이전판본,
                   @변경감사_이후판본,
                   @변경감사_처리자,
                   @변경감사_사유,
                   @변경감사_시각,
                   @변경감사_결과
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @지출심사ID = NULL;
        SET @지출ID = NULL;
        SET @변경감사ID = NULL;




        IF CASE WHEN (@지출심사_지출=@지출_ID
                AND @지출심사_심사자=@본인
                AND @지출_기대상태=N'신청'
                AND @지출_상태=@지출심사_결정
                AND (@지출심사_결정=N'보완'
                OR EXISTS(SELECT 1
                FROM dbo.지출 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@지출_ID
                AND 증빙=@지출심사_증빙))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 지출심사 반영
        SELECT @지출심사ID = ID
        FROM dbo.[지출심사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [지출] = @지출심사_지출 AND [순번] = @지출심사_순번;
        IF @지출심사ID IS NULL
        BEGIN
            INSERT INTO dbo.[지출심사] (
                [지출],
                [순번],
                [증빙],
                [심사자],
                [심사시각],
                [결정],
                [사유]
            )
            VALUES (
                @지출심사_지출,
                @지출심사_순번,
                @지출심사_증빙,
                @지출심사_심사자,
                @지출심사_심사시각,
                @지출심사_결정,
                @지출심사_사유
            );
            SET @지출심사ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [지출],
                   [순번],
                   [증빙],
                   [심사자],
                   [심사시각],
                   [결정],
                   [사유]
            FROM dbo.[지출심사] WHERE ID=@지출심사ID
            INTERSECT
            SELECT @지출심사_지출,
                   @지출심사_순번,
                   @지출심사_증빙,
                   @지출심사_심사자,
                   @지출심사_심사시각,
                   @지출심사_결정,
                   @지출심사_사유
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 지출 반영
        SELECT @지출ID = ID
        FROM dbo.[지출] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @지출_ID;
        IF @지출ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[지출] WHERE ID=@지출ID
            INTERSECT
            SELECT @지출_상태
        )
        BEGIN
            UPDATE dbo.[지출]
            SET [상태] = @지출_상태
            WHERE ID = @지출ID AND EXISTS (SELECT [상태] INTERSECT SELECT @지출_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 변경감사 반영
        SELECT @변경감사ID = ID
        FROM dbo.[변경감사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @변경감사_요청키;
        IF @변경감사ID IS NULL
        BEGIN
            INSERT INTO dbo.[변경감사] (
                [요청키],
                [대상종류],
                [대상참조],
                [이전판본],
                [이후판본],
                [처리자],
                [사유],
                [시각],
                [결과]
            )
            VALUES (
                @변경감사_요청키,
                @변경감사_대상종류,
                @변경감사_대상참조,
                @변경감사_이전판본,
                @변경감사_이후판본,
                @변경감사_처리자,
                @변경감사_사유,
                @변경감사_시각,
                @변경감사_결과
            );
            SET @변경감사ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [대상종류],
                   [대상참조],
                   [이전판본],
                   [이후판본],
                   [처리자],
                   [사유],
                   [시각],
                   [결과]
            FROM dbo.[변경감사] WHERE ID=@변경감사ID
            INTERSECT
            SELECT @변경감사_요청키,
                   @변경감사_대상종류,
                   @변경감사_대상참조,
                   @변경감사_이전판본,
                   @변경감사_이후판본,
                   @변경감사_처리자,
                   @변경감사_사유,
                   @변경감사_시각,
                   @변경감사_결과
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @지출심사ID = NULL;
        SET @지출ID = NULL;
        SET @변경감사ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-112 · 승인된 심사와 같은 통화의 실제 지급만 원장에 추가한다. 지급키 재사용으로 이중 반영하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P112_지급사실기록
    @실행주체 nvarchar(180),
    @지급내역_심사 bigint,
    @지급내역_지급키 nvarchar(180),
    @지급내역_지급시각 datetime2(3),
    @지급내역_금액 decimal(19,4),
    @지급내역_통화 nvarchar(80),
    @지급내역_확인자 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @지급내역ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @지급내역ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @지급내역_심사 IS NULL
        OR @지급내역_지급키 IS NULL OR LEN(@지급내역_지급키) = 0
        OR @지급내역_지급시각 IS NULL
        OR @지급내역_금액 IS NULL
        OR @지급내역_통화 IS NULL OR LEN(@지급내역_통화) = 0
        OR @지급내역_확인자 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-112'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @지급내역ID = ID
        FROM dbo.[지급내역] WITH (UPDLOCK, HOLDLOCK)
        WHERE [지급키] = @지급내역_지급키;
        IF @지급내역ID IS NULL OR NOT EXISTS (
            SELECT [심사],
                   [지급키],
                   [지급시각],
                   [금액],
                   [통화],
                   [확인자]
            FROM dbo.[지급내역] WHERE ID=@지급내역ID
            INTERSECT
            SELECT @지급내역_심사,
                   @지급내역_지급키,
                   @지급내역_지급시각,
                   @지급내역_금액,
                   @지급내역_통화,
                   @지급내역_확인자
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @지급내역ID = NULL;




        IF CASE WHEN (@지급내역_금액>0
                AND EXISTS(SELECT 1
                FROM dbo.지출심사 g WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.지출 e WITH (UPDLOCK, HOLDLOCK) ON e.ID=g.지출
                WHERE g.ID=@지급내역_심사
                AND g.결정=N'승인'
                AND e.상태=N'승인'
                AND e.통화=@지급내역_통화)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 지급내역 반영
        SELECT @지급내역ID = ID
        FROM dbo.[지급내역] WITH (UPDLOCK, HOLDLOCK)
        WHERE [지급키] = @지급내역_지급키;
        IF @지급내역ID IS NULL
        BEGIN
            INSERT INTO dbo.[지급내역] (
                [심사],
                [지급키],
                [지급시각],
                [금액],
                [통화],
                [확인자]
            )
            VALUES (
                @지급내역_심사,
                @지급내역_지급키,
                @지급내역_지급시각,
                @지급내역_금액,
                @지급내역_통화,
                @지급내역_확인자
            );
            SET @지급내역ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [심사],
                   [지급키],
                   [지급시각],
                   [금액],
                   [통화],
                   [확인자]
            FROM dbo.[지급내역] WHERE ID=@지급내역ID
            INTERSECT
            SELECT @지급내역_심사,
                   @지급내역_지급키,
                   @지급내역_지급시각,
                   @지급내역_금액,
                   @지급내역_통화,
                   @지급내역_확인자
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @지급내역ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-113 · 지급별 전표·세무 연결의 성공과 실패를 별도로 남긴다
CREATE OR ALTER PROCEDURE dbo.GL_P113_전표연결결과
    @실행주체 nvarchar(180),
    @회계연계_지급 bigint,
    @회계연계_종류 nvarchar(80),
    @회계연계_대상키 nvarchar(180),
    @회계연계_상태 nvarchar(24),
    @회계연계_확인시각 datetime2(3),
    @회계연계_사유 nvarchar(max),
    @회계연계_기대대상키 nvarchar(180),
    @회계연계_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @회계연계ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @회계연계ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @회계연계_지급 IS NULL
        OR @회계연계_종류 IS NULL OR LEN(@회계연계_종류) = 0
        OR @회계연계_상태 IS NULL OR LEN(@회계연계_상태) = 0
        OR @회계연계_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-113'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @회계연계ID = ID
        FROM dbo.[회계연계] WITH (UPDLOCK, HOLDLOCK)
        WHERE [지급] = @회계연계_지급 AND [종류] = @회계연계_종류;
        IF @회계연계ID IS NULL OR NOT EXISTS (
            SELECT [대상키],
                   [상태],
                   [확인시각],
                   [사유]
            FROM dbo.[회계연계] WHERE ID=@회계연계ID
            INTERSECT
            SELECT @회계연계_대상키,
                   @회계연계_상태,
                   @회계연계_확인시각,
                   @회계연계_사유
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @회계연계ID = NULL;




        -- 회계연계 반영
        SELECT @회계연계ID = ID
        FROM dbo.[회계연계] WITH (UPDLOCK, HOLDLOCK)
        WHERE [지급] = @회계연계_지급 AND [종류] = @회계연계_종류;
        IF @회계연계ID IS NULL
        BEGIN
            IF @회계연계_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[회계연계] ([지급], [종류], [대상키], [상태], [확인시각], [사유])
            VALUES (
                @회계연계_지급,
                @회계연계_종류,
                @회계연계_대상키,
                @회계연계_상태,
                @회계연계_확인시각,
                @회계연계_사유
            );
            SET @회계연계ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [대상키],
                   [상태],
                   [확인시각],
                   [사유]
            FROM dbo.[회계연계] WHERE ID=@회계연계ID
            INTERSECT
            SELECT @회계연계_대상키,
                   @회계연계_상태,
                   @회계연계_확인시각,
                   @회계연계_사유
        )
        BEGIN
            IF @회계연계_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[회계연계]
            SET [대상키] = @회계연계_대상키,
                [상태] = @회계연계_상태,
                [확인시각] = @회계연계_확인시각,
                [사유] = @회계연계_사유
            WHERE ID = @회계연계ID AND EXISTS (SELECT [대상키] INTERSECT SELECT @회계연계_기대대상키);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @회계연계ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-114 · 동일 통화 내 지출일 기준 원자료를 반환한다. 승인과 지급을 동일시하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P114_지출내역조회
    @실행주체 nvarchar(180),
    @지출_통화 nvarchar(80),
    @시작 date,
    @끝 date,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @지출_통화 IS NULL OR LEN(@지출_통화) = 0
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-114'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[제출키],
               r.[신청자],
               r.[지출일],
               r.[금액],
               r.[통화],
               r.[증빙],
               r.[예산],
               r.[구독],
               r.[상태]
        INTO #조회범위
        FROM dbo.[지출] AS r
        WHERE r.[통화] = @지출_통화
          AND r.[지출일] >= @시작
          AND r.[지출일] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [제출키],
               [신청자],
               [지출일],
               [금액],
               [통화],
               [증빙],
               [예산],
               [구독],
               [상태]
        FROM #조회범위
        ORDER BY 지출일 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-115 · 계약별 매출·환불·입금 원장을 추가한다. 환불은 동일 통화의 원거래와 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P115_제휴거래적재
    @실행주체 nvarchar(180),
    @제휴거래_계약 bigint,
    @제휴거래_거래키 nvarchar(180),
    @제휴거래_구분 nvarchar(24),
    @제휴거래_금액 decimal(19,4),
    @제휴거래_통화 nvarchar(80),
    @제휴거래_발생시각 datetime2(3),
    @제휴거래_원거래 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @제휴거래ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @제휴거래ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @제휴거래_계약 IS NULL
        OR @제휴거래_거래키 IS NULL OR LEN(@제휴거래_거래키) = 0
        OR @제휴거래_구분 IS NULL OR LEN(@제휴거래_구분) = 0
        OR @제휴거래_금액 IS NULL
        OR @제휴거래_통화 IS NULL OR LEN(@제휴거래_통화) = 0
        OR @제휴거래_발생시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-115'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @제휴거래ID = ID
        FROM dbo.[제휴거래] WITH (UPDLOCK, HOLDLOCK)
        WHERE [계약] = @제휴거래_계약 AND [거래키] = @제휴거래_거래키;
        IF @제휴거래ID IS NULL OR NOT EXISTS (
            SELECT [계약],
                   [거래키],
                   [구분],
                   [금액],
                   [통화],
                   [발생시각],
                   [원거래]
            FROM dbo.[제휴거래] WHERE ID=@제휴거래ID
            INTERSECT
            SELECT @제휴거래_계약,
                   @제휴거래_거래키,
                   @제휴거래_구분,
                   @제휴거래_금액,
                   @제휴거래_통화,
                   @제휴거래_발생시각,
                   @제휴거래_원거래
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @제휴거래ID = NULL;




        IF CASE WHEN (@제휴거래_구분<>N'환불'
                OR EXISTS(SELECT 1
                FROM dbo.제휴거래 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@제휴거래_원거래
                AND 구분=N'매출'
                AND 계약=@제휴거래_계약
                AND 통화=@제휴거래_통화)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 제휴거래 반영
        SELECT @제휴거래ID = ID
        FROM dbo.[제휴거래] WITH (UPDLOCK, HOLDLOCK)
        WHERE [계약] = @제휴거래_계약 AND [거래키] = @제휴거래_거래키;
        IF @제휴거래ID IS NULL
        BEGIN
            INSERT INTO dbo.[제휴거래] (
                [계약],
                [거래키],
                [구분],
                [금액],
                [통화],
                [발생시각],
                [원거래]
            )
            VALUES (
                @제휴거래_계약,
                @제휴거래_거래키,
                @제휴거래_구분,
                @제휴거래_금액,
                @제휴거래_통화,
                @제휴거래_발생시각,
                @제휴거래_원거래
            );
            SET @제휴거래ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [계약],
                   [거래키],
                   [구분],
                   [금액],
                   [통화],
                   [발생시각],
                   [원거래]
            FROM dbo.[제휴거래] WHERE ID=@제휴거래ID
            INTERSECT
            SELECT @제휴거래_계약,
                   @제휴거래_거래키,
                   @제휴거래_구분,
                   @제휴거래_금액,
                   @제휴거래_통화,
                   @제휴거래_발생시각,
                   @제휴거래_원거래
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @제휴거래ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-116 · 계약·기간·통화의 매출 합에서 환불과 입금을 빼고 입력 차액과 일치해야 검토 기록을 남긴다
CREATE OR ALTER PROCEDURE dbo.GL_P116_차액검토기록
    @실행주체 nvarchar(180),
    @정산대조_계약 bigint,
    @정산대조_시작일 date,
    @정산대조_종료일 date,
    @정산대조_통화 nvarchar(80),
    @정산대조_검토시각 datetime2(3),
    @정산대조_담당자 bigint,
    @정산대조_상담자 bigint,
    @정산대조_차액 decimal(19,4),
    @정산대조_사유 nvarchar(max),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @정산대조ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @정산대조ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @정산대조_계약 IS NULL
        OR @정산대조_시작일 IS NULL
        OR @정산대조_종료일 IS NULL
        OR @정산대조_통화 IS NULL OR LEN(@정산대조_통화) = 0
        OR @정산대조_검토시각 IS NULL
        OR @정산대조_담당자 IS NULL
        OR @정산대조_차액 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-116'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @정산대조ID = ID
        FROM dbo.[정산대조] WITH (UPDLOCK, HOLDLOCK)
       
                WHERE [계약] = @정산대조_계약
                AND [시작일] = @정산대조_시작일
                AND [종료일] = @정산대조_종료일
                AND [통화] = @정산대조_통화
                AND [검토시각] = @정산대조_검토시각;
        IF @정산대조ID IS NULL OR NOT EXISTS (
            SELECT [계약],
                   [시작일],
                   [종료일],
                   [통화],
                   [검토시각],
                   [담당자],
                   [상담자],
                   [차액],
                   [사유]
            FROM dbo.[정산대조] WHERE ID=@정산대조ID
            INTERSECT
            SELECT @정산대조_계약,
                   @정산대조_시작일,
                   @정산대조_종료일,
                   @정산대조_통화,
                   @정산대조_검토시각,
                   @정산대조_담당자,
                   @정산대조_상담자,
                   @정산대조_차액,
                   @정산대조_사유
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @정산대조ID = NULL;




        IF CASE WHEN (@정산대조_차액=(SELECT COALESCE(SUM(CASE WHEN 구분=N'매출' THEN 금액 ELSE -금액 END),0)
                FROM dbo.제휴거래 WITH (UPDLOCK, HOLDLOCK)
                WHERE 계약=@정산대조_계약
                AND 통화=@정산대조_통화
                AND 발생시각>=@정산대조_시작일
                AND 발생시각<DATEADD(DAY,1,@정산대조_종료일))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 정산대조 반영
        SELECT @정산대조ID = ID
        FROM dbo.[정산대조] WITH (UPDLOCK, HOLDLOCK)
       
                WHERE [계약] = @정산대조_계약
                AND [시작일] = @정산대조_시작일
                AND [종료일] = @정산대조_종료일
                AND [통화] = @정산대조_통화
                AND [검토시각] = @정산대조_검토시각;
        IF @정산대조ID IS NULL
        BEGIN
            INSERT INTO dbo.[정산대조] (
                [계약],
                [시작일],
                [종료일],
                [통화],
                [검토시각],
                [담당자],
                [상담자],
                [차액],
                [사유]
            )
            VALUES (
                @정산대조_계약,
                @정산대조_시작일,
                @정산대조_종료일,
                @정산대조_통화,
                @정산대조_검토시각,
                @정산대조_담당자,
                @정산대조_상담자,
                @정산대조_차액,
                @정산대조_사유
            );
            SET @정산대조ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [계약],
                   [시작일],
                   [종료일],
                   [통화],
                   [검토시각],
                   [담당자],
                   [상담자],
                   [차액],
                   [사유]
            FROM dbo.[정산대조] WHERE ID=@정산대조ID
            INTERSECT
            SELECT @정산대조_계약,
                   @정산대조_시작일,
                   @정산대조_종료일,
                   @정산대조_통화,
                   @정산대조_검토시각,
                   @정산대조_담당자,
                   @정산대조_상담자,
                   @정산대조_차액,
                   @정산대조_사유
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @정산대조ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-117 · 계약별 비용·갱신일을 관리하고 해지 여부를 구분한다
CREATE OR ALTER PROCEDURE dbo.GL_P117_구독갱신반영
    @실행주체 nvarchar(180),
    @구독_계약키 nvarchar(180),
    @구독_서비스명 nvarchar(160),
    @구독_비용 decimal(19,4),
    @구독_통화 nvarchar(80),
    @구독_갱신일 date,
    @구독_상태 nvarchar(24),
    @구독_기대서비스명 nvarchar(160),
    @구독_신규 bit,
    @시작 date,
    @끝 date,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @구독ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @구독ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @구독_계약키 IS NULL OR LEN(@구독_계약키) = 0
        OR @구독_서비스명 IS NULL OR LEN(@구독_서비스명) = 0
        OR @구독_비용 IS NULL
        OR @구독_통화 IS NULL OR LEN(@구독_통화) = 0
        OR @구독_갱신일 IS NULL
        OR @구독_상태 IS NULL OR LEN(@구독_상태) = 0
        OR @구독_신규 IS NULL
        OR @시작 IS NULL
        OR @끝 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-117'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @구독ID = ID
        FROM dbo.[구독] WITH (UPDLOCK, HOLDLOCK)
        WHERE [계약키] = @구독_계약키;
        IF @구독ID IS NULL OR NOT EXISTS (
            SELECT [서비스명],
                   [비용],
                   [통화],
                   [갱신일],
                   [상태]
            FROM dbo.[구독] WHERE ID=@구독ID
            INTERSECT
            SELECT @구독_서비스명,
                   @구독_비용,
                   @구독_통화,
                   @구독_갱신일,
                   @구독_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @구독ID = NULL;




        -- 구독 반영
        SELECT @구독ID = ID
        FROM dbo.[구독] WITH (UPDLOCK, HOLDLOCK)
        WHERE [계약키] = @구독_계약키;
        IF @구독ID IS NULL
        BEGIN
            IF @구독_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[구독] ([계약키], [서비스명], [비용], [통화], [갱신일], [상태])
            VALUES (@구독_계약키, @구독_서비스명, @구독_비용, @구독_통화, @구독_갱신일, @구독_상태);
            SET @구독ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [서비스명],
                   [비용],
                   [통화],
                   [갱신일],
                   [상태]
            FROM dbo.[구독] WHERE ID=@구독ID
            INTERSECT
            SELECT @구독_서비스명,
                   @구독_비용,
                   @구독_통화,
                   @구독_갱신일,
                   @구독_상태
        )
        BEGIN
            IF @구독_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[구독]
            SET [서비스명] = @구독_서비스명,
                [비용] = @구독_비용,
                [통화] = @구독_통화,
                [갱신일] = @구독_갱신일,
                [상태] = @구독_상태
            WHERE ID = @구독ID AND EXISTS (SELECT [서비스명] INTERSECT SELECT @구독_기대서비스명);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @구독ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-118 · 갱신일 기준으로 만료·해지 검토 대상을 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P118_갱신예정조회
    @실행주체 nvarchar(180),
    @구독_상태 nvarchar(24),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @구독_상태 IS NULL OR LEN(@구독_상태) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-118'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[계약키],
               r.[서비스명],
               r.[비용],
               r.[통화],
               r.[갱신일],
               r.[상태]
        INTO #조회범위
        FROM dbo.[구독] AS r
        WHERE r.[상태] = @구독_상태;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [계약키],
               [서비스명],
               [비용],
               [통화],
               [갱신일],
               [상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-119 · 회사 자산번호별로 장비를 구분한다
CREATE OR ALTER PROCEDURE dbo.GL_P119_장비원부등록
    @실행주체 nvarchar(180),
    @장비_자산번호 nvarchar(80),
    @장비_장비명 nvarchar(160),
    @장비_사용여부 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @장비ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @장비ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @장비_자산번호 IS NULL OR LEN(@장비_자산번호) = 0
        OR @장비_장비명 IS NULL OR LEN(@장비_장비명) = 0
        OR @장비_사용여부 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-119'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @장비ID = ID
        FROM dbo.[장비] WITH (UPDLOCK, HOLDLOCK)
        WHERE [자산번호] = @장비_자산번호;
        IF @장비ID IS NULL OR NOT EXISTS (
            SELECT [자산번호],
                   [장비명],
                   [사용여부]
            FROM dbo.[장비] WHERE ID=@장비ID
            INTERSECT
            SELECT @장비_자산번호,
                   @장비_장비명,
                   @장비_사용여부
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @장비ID = NULL;




        -- 장비 반영
        SELECT @장비ID = ID
        FROM dbo.[장비] WITH (UPDLOCK, HOLDLOCK)
        WHERE [자산번호] = @장비_자산번호;
        IF @장비ID IS NULL
        BEGIN
            INSERT INTO dbo.[장비] ([자산번호], [장비명], [사용여부])
            VALUES (@장비_자산번호, @장비_장비명, @장비_사용여부);
            SET @장비ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [자산번호],
                   [장비명],
                   [사용여부]
            FROM dbo.[장비] WHERE ID=@장비ID
            INTERSECT
            SELECT @장비_자산번호,
                   @장비_장비명,
                   @장비_사용여부
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @장비ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-120 · 장비별 마지막 순번을 기준으로 미반납 장비 재반출과 다른 사람의 반납을 막는다
CREATE OR ALTER PROCEDURE dbo.GL_P120_장비이동확정
    @실행주체 nvarchar(180),
    @장비이동_장비 bigint,
    @장비이동_순번 int,
    @장비이동_직원 bigint,
    @장비이동_구분 nvarchar(24),
    @장비이동_이동시각 datetime2(3),
    @장비이동_요청키 uniqueidentifier,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @장비이동ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @장비이동ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @장비이동_장비 IS NULL
        OR @장비이동_순번 IS NULL
        OR @장비이동_직원 IS NULL
        OR @장비이동_구분 IS NULL OR LEN(@장비이동_구분) = 0
        OR @장비이동_이동시각 IS NULL
        OR @장비이동_요청키 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-120'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @장비이동ID = ID
        FROM dbo.[장비이동] WITH (UPDLOCK, HOLDLOCK)
        WHERE [장비] = @장비이동_장비 AND [순번] = @장비이동_순번;
        IF @장비이동ID IS NULL OR NOT EXISTS (
            SELECT [장비],
                   [순번],
                   [직원],
                   [구분],
                   [이동시각],
                   [요청키]
            FROM dbo.[장비이동] WHERE ID=@장비이동ID
            INTERSECT
            SELECT @장비이동_장비,
                   @장비이동_순번,
                   @장비이동_직원,
                   @장비이동_구분,
                   @장비이동_이동시각,
                   @장비이동_요청키
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @장비이동ID = NULL;




        IF CASE WHEN (@장비이동_순번=(SELECT COALESCE(MAX(순번),0)+1
                FROM dbo.장비이동 WITH (UPDLOCK, HOLDLOCK)
                WHERE 장비=@장비이동_장비)
                AND ((@장비이동_구분=N'반출'
                AND EXISTS(SELECT 1
                FROM dbo.장비 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@장비이동_장비
                AND 사용여부=1)
                AND NOT EXISTS(SELECT 1
                FROM dbo.장비이동 WITH (UPDLOCK, HOLDLOCK)
                WHERE 장비=@장비이동_장비
                AND 순번=@장비이동_순번-1
                AND 구분=N'반출'))
                OR (@장비이동_구분=N'반납'
                AND EXISTS(SELECT 1
                FROM dbo.장비이동 WITH (UPDLOCK, HOLDLOCK)
                WHERE 장비=@장비이동_장비
                AND 순번=@장비이동_순번-1
                AND 구분=N'반출'
                AND 직원=@장비이동_직원)))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 장비이동 반영
        SELECT @장비이동ID = ID
        FROM dbo.[장비이동] WITH (UPDLOCK, HOLDLOCK)
        WHERE [장비] = @장비이동_장비 AND [순번] = @장비이동_순번;
        IF @장비이동ID IS NULL
        BEGIN
            INSERT INTO dbo.[장비이동] ([장비], [순번], [직원], [구분], [이동시각], [요청키])
            VALUES (
                @장비이동_장비,
                @장비이동_순번,
                @장비이동_직원,
                @장비이동_구분,
                @장비이동_이동시각,
                @장비이동_요청키
            );
            SET @장비이동ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [장비],
                   [순번],
                   [직원],
                   [구분],
                   [이동시각],
                   [요청키]
            FROM dbo.[장비이동] WHERE ID=@장비이동ID
            INTERSECT
            SELECT @장비이동_장비,
                   @장비이동_순번,
                   @장비이동_직원,
                   @장비이동_구분,
                   @장비이동_이동시각,
                   @장비이동_요청키
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @장비이동ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-121 · 이동 순번으로 보유자를 확인한다. 최종 반납이면 대여 가능하다
CREATE OR ALTER PROCEDURE dbo.GL_P121_장비이력조회
    @실행주체 nvarchar(180),
    @장비이동_장비 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @장비이동_장비 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-121'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[장비],
               r.[순번],
               r.[직원],
               r.[구분],
               r.[이동시각],
               r.[요청키]
        INTO #조회범위
        FROM dbo.[장비이동] AS r
        WHERE r.[장비] = @장비이동_장비;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [장비],
               [순번],
               [직원],
               [구분],
               [이동시각],
               [요청키]
        FROM #조회범위
        ORDER BY 순번 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-122 · 본인 기간과 대체자를 검토하고 신청 상태로 등록한다
CREATE OR ALTER PROCEDURE dbo.GL_P122_휴가신청
    @실행주체 nvarchar(180),
    @휴가_신청키 uniqueidentifier,
    @휴가_직원 bigint,
    @휴가_시작일 date,
    @휴가_종료일 date,
    @휴가_대체자 bigint,
    @휴가_승인자 bigint,
    @휴가_상태 nvarchar(24),
    @휴가_결정시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @휴가ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @휴가ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @휴가_신청키 IS NULL
        OR @휴가_직원 IS NULL
        OR @휴가_시작일 IS NULL
        OR @휴가_종료일 IS NULL
        OR @휴가_상태 IS NULL OR LEN(@휴가_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-122'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @휴가ID = ID
        FROM dbo.[휴가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [신청키] = @휴가_신청키;
        IF @휴가ID IS NULL OR NOT EXISTS (
            SELECT [신청키],
                   [직원],
                   [시작일],
                   [종료일],
                   [대체자],
                   [승인자],
                   [상태],
                   [결정시각]
            FROM dbo.[휴가] WHERE ID=@휴가ID
            INTERSECT
            SELECT @휴가_신청키,
                   @휴가_직원,
                   @휴가_시작일,
                   @휴가_종료일,
                   @휴가_대체자,
                   @휴가_승인자,
                   @휴가_상태,
                   @휴가_결정시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @휴가ID = NULL;




        IF CASE WHEN (@휴가_직원=@본인 AND @휴가_상태=N'신청' AND @휴가_승인자 IS NULL) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 휴가 반영
        SELECT @휴가ID = ID
        FROM dbo.[휴가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [신청키] = @휴가_신청키;
        IF @휴가ID IS NULL
        BEGIN
            INSERT INTO dbo.[휴가] (
                [신청키],
                [직원],
                [시작일],
                [종료일],
                [대체자],
                [승인자],
                [상태],
                [결정시각]
            )
            VALUES (
                @휴가_신청키,
                @휴가_직원,
                @휴가_시작일,
                @휴가_종료일,
                @휴가_대체자,
                @휴가_승인자,
                @휴가_상태,
                @휴가_결정시각
            );
            SET @휴가ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [신청키],
                   [직원],
                   [시작일],
                   [종료일],
                   [대체자],
                   [승인자],
                   [상태],
                   [결정시각]
            FROM dbo.[휴가] WHERE ID=@휴가ID
            INTERSECT
            SELECT @휴가_신청키,
                   @휴가_직원,
                   @휴가_시작일,
                   @휴가_종료일,
                   @휴가_대체자,
                   @휴가_승인자,
                   @휴가_상태,
                   @휴가_결정시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @휴가ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-123 · 현재 승인권자가 신청을 승인 또는 반려한다. 반려는 잔액에 반영하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P123_휴가승인결정
    @실행주체 nvarchar(180),
    @휴가_ID bigint,
    @휴가_승인자 bigint,
    @휴가_상태 nvarchar(24),
    @휴가_결정시각 datetime2(3),
    @휴가_기대승인자 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @휴가ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @휴가ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @휴가_ID IS NULL
        OR @휴가_상태 IS NULL OR LEN(@휴가_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-123'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @휴가ID = ID
        FROM dbo.[휴가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @휴가_ID;
        IF @휴가ID IS NULL OR NOT EXISTS (
            SELECT [상태],
                   [승인자],
                   [결정시각]
            FROM dbo.[휴가] WHERE ID=@휴가ID
            INTERSECT
            SELECT @휴가_상태,
                   @휴가_승인자,
                   @휴가_결정시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @휴가ID = NULL;




        IF CASE WHEN (@휴가_승인자=@본인
                AND @휴가_상태 IN(N'승인',N'반려')
                AND EXISTS(SELECT 1
                FROM dbo.휴가 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@휴가_ID
                AND 상태=N'신청')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 휴가 반영
        SELECT @휴가ID = ID
        FROM dbo.[휴가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @휴가_ID;
        IF @휴가ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태],
                   [승인자],
                   [결정시각]
            FROM dbo.[휴가] WHERE ID=@휴가ID
            INTERSECT
            SELECT @휴가_상태,
                   @휴가_승인자,
                   @휴가_결정시각
        )
        BEGIN
            UPDATE dbo.[휴가]
            SET [상태] = @휴가_상태,
                [승인자] = @휴가_승인자,
                [결정시각] = @휴가_결정시각
            WHERE ID = @휴가ID AND EXISTS (SELECT [승인자] INTERSECT SELECT @휴가_기대승인자);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @휴가ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-124 · 사용은 승인된 휴가에 음수로 반영하고 부여는 양수로 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P124_연차사용기록
    @실행주체 nvarchar(180),
    @연차변동_직원 bigint,
    @연차변동_휴가 bigint,
    @연차변동_변동키 uniqueidentifier,
    @연차변동_변동일 date,
    @연차변동_일수 decimal(28,10),
    @연차변동_사유 nvarchar(500),
    @연차변동_담당자 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @연차변동ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @연차변동ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @연차변동_직원 IS NULL
        OR @연차변동_변동키 IS NULL
        OR @연차변동_변동일 IS NULL
        OR @연차변동_일수 IS NULL
        OR @연차변동_사유 IS NULL OR LEN(@연차변동_사유) = 0
        OR @연차변동_담당자 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-124'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @연차변동ID = ID
        FROM dbo.[연차변동] WITH (UPDLOCK, HOLDLOCK)
        WHERE [변동키] = @연차변동_변동키;
        IF @연차변동ID IS NULL OR NOT EXISTS (
            SELECT [직원],
                   [휴가],
                   [변동키],
                   [변동일],
                   [일수],
                   [사유],
                   [담당자]
            FROM dbo.[연차변동] WHERE ID=@연차변동ID
            INTERSECT
            SELECT @연차변동_직원,
                   @연차변동_휴가,
                   @연차변동_변동키,
                   @연차변동_변동일,
                   @연차변동_일수,
                   @연차변동_사유,
                   @연차변동_담당자
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @연차변동ID = NULL;




        IF CASE WHEN ((@연차변동_휴가 IS NULL
                AND @연차변동_일수>0)
                OR (@연차변동_일수<0
                AND EXISTS(SELECT 1
                FROM dbo.휴가 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@연차변동_휴가
                AND 직원=@연차변동_직원
                AND 상태=N'승인'))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 연차변동 반영
        SELECT @연차변동ID = ID
        FROM dbo.[연차변동] WITH (UPDLOCK, HOLDLOCK)
        WHERE [변동키] = @연차변동_변동키;
        IF @연차변동ID IS NULL
        BEGIN
            INSERT INTO dbo.[연차변동] (
                [직원],
                [휴가],
                [변동키],
                [변동일],
                [일수],
                [사유],
                [담당자]
            )
            VALUES (
                @연차변동_직원,
                @연차변동_휴가,
                @연차변동_변동키,
                @연차변동_변동일,
                @연차변동_일수,
                @연차변동_사유,
                @연차변동_담당자
            );
            SET @연차변동ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [직원],
                   [휴가],
                   [변동키],
                   [변동일],
                   [일수],
                   [사유],
                   [담당자]
            FROM dbo.[연차변동] WHERE ID=@연차변동ID
            INTERSECT
            SELECT @연차변동_직원,
                   @연차변동_휴가,
                   @연차변동_변동키,
                   @연차변동_변동일,
                   @연차변동_일수,
                   @연차변동_사유,
                   @연차변동_담당자
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @연차변동ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-125 · 해당 직원의 기존 차감 순액만큼 양수 복원 후 취소한다. 중복 복원은 거부한다
CREATE OR ALTER PROCEDURE dbo.GL_P125_사용휴가취소
    @실행주체 nvarchar(180),
    @휴가_ID bigint,
    @휴가_상태 nvarchar(24),
    @휴가_기대상태 nvarchar(24),
    @연차변동_직원 bigint,
    @연차변동_휴가 bigint,
    @연차변동_변동키 uniqueidentifier,
    @연차변동_변동일 date,
    @연차변동_일수 decimal(28,10),
    @연차변동_사유 nvarchar(500),
    @연차변동_담당자 bigint,
    @변경감사_요청키 uniqueidentifier,
    @변경감사_대상종류 nvarchar(80),
    @변경감사_대상참조 nvarchar(180),
    @변경감사_이전판본 nvarchar(180),
    @변경감사_이후판본 nvarchar(180),
    @변경감사_처리자 bigint,
    @변경감사_사유 nvarchar(max),
    @변경감사_시각 datetime2(3),
    @변경감사_결과 nvarchar(80),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @휴가ID bigint OUTPUT,
    @연차변동ID bigint OUTPUT,
    @변경감사ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @휴가ID = NULL;
    SET @연차변동ID = NULL;
    SET @변경감사ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @휴가_ID IS NULL
        OR @휴가_상태 IS NULL OR LEN(@휴가_상태) = 0
        OR @휴가_기대상태 IS NULL OR LEN(@휴가_기대상태) = 0
        OR @연차변동_직원 IS NULL
        OR @연차변동_변동키 IS NULL
        OR @연차변동_변동일 IS NULL
        OR @연차변동_일수 IS NULL
        OR @연차변동_사유 IS NULL OR LEN(@연차변동_사유) = 0
        OR @연차변동_담당자 IS NULL
        OR @변경감사_요청키 IS NULL
        OR @변경감사_대상종류 IS NULL OR LEN(@변경감사_대상종류) = 0
        OR @변경감사_대상참조 IS NULL OR LEN(@변경감사_대상참조) = 0
        OR @변경감사_처리자 IS NULL
        OR @변경감사_사유 IS NULL OR LEN(@변경감사_사유) = 0
        OR @변경감사_시각 IS NULL
        OR @변경감사_결과 IS NULL OR LEN(@변경감사_결과) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-125'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @휴가ID = ID
        FROM dbo.[휴가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @휴가_ID;
        IF @휴가ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[휴가] WHERE ID=@휴가ID
            INTERSECT
            SELECT @휴가_상태
        ) SET @일치 = 0;
        SELECT @연차변동ID = ID
        FROM dbo.[연차변동] WITH (UPDLOCK, HOLDLOCK)
        WHERE [변동키] = @연차변동_변동키;
        IF @연차변동ID IS NULL OR NOT EXISTS (
            SELECT [직원],
                   [휴가],
                   [변동키],
                   [변동일],
                   [일수],
                   [사유],
                   [담당자]
            FROM dbo.[연차변동] WHERE ID=@연차변동ID
            INTERSECT
            SELECT @연차변동_직원,
                   @연차변동_휴가,
                   @연차변동_변동키,
                   @연차변동_변동일,
                   @연차변동_일수,
                   @연차변동_사유,
                   @연차변동_담당자
        ) SET @일치 = 0;
        SELECT @변경감사ID = ID
        FROM dbo.[변경감사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @변경감사_요청키;
        IF @변경감사ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [대상종류],
                   [대상참조],
                   [이전판본],
                   [이후판본],
                   [처리자],
                   [사유],
                   [시각],
                   [결과]
            FROM dbo.[변경감사] WHERE ID=@변경감사ID
            INTERSECT
            SELECT @변경감사_요청키,
                   @변경감사_대상종류,
                   @변경감사_대상참조,
                   @변경감사_이전판본,
                   @변경감사_이후판본,
                   @변경감사_처리자,
                   @변경감사_사유,
                   @변경감사_시각,
                   @변경감사_결과
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @휴가ID = NULL;
        SET @연차변동ID = NULL;
        SET @변경감사ID = NULL;




        IF CASE WHEN (@휴가_상태=N'취소'
                AND @휴가_기대상태=N'승인'
                AND @연차변동_휴가=@휴가_ID
                AND @연차변동_일수>0
                AND @연차변동_일수=(SELECT -SUM(일수)
                FROM dbo.연차변동 WITH (UPDLOCK, HOLDLOCK)
                WHERE 휴가=@휴가_ID
                AND 직원=@연차변동_직원)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 휴가 반영
        SELECT @휴가ID = ID
        FROM dbo.[휴가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @휴가_ID;
        IF @휴가ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[휴가] WHERE ID=@휴가ID
            INTERSECT
            SELECT @휴가_상태
        )
        BEGIN
            UPDATE dbo.[휴가]
            SET [상태] = @휴가_상태
            WHERE ID = @휴가ID AND EXISTS (SELECT [상태] INTERSECT SELECT @휴가_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 연차변동 반영
        SELECT @연차변동ID = ID
        FROM dbo.[연차변동] WITH (UPDLOCK, HOLDLOCK)
        WHERE [변동키] = @연차변동_변동키;
        IF @연차변동ID IS NULL
        BEGIN
            INSERT INTO dbo.[연차변동] (
                [직원],
                [휴가],
                [변동키],
                [변동일],
                [일수],
                [사유],
                [담당자]
            )
            VALUES (
                @연차변동_직원,
                @연차변동_휴가,
                @연차변동_변동키,
                @연차변동_변동일,
                @연차변동_일수,
                @연차변동_사유,
                @연차변동_담당자
            );
            SET @연차변동ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [직원],
                   [휴가],
                   [변동키],
                   [변동일],
                   [일수],
                   [사유],
                   [담당자]
            FROM dbo.[연차변동] WHERE ID=@연차변동ID
            INTERSECT
            SELECT @연차변동_직원,
                   @연차변동_휴가,
                   @연차변동_변동키,
                   @연차변동_변동일,
                   @연차변동_일수,
                   @연차변동_사유,
                   @연차변동_담당자
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 변경감사 반영
        SELECT @변경감사ID = ID
        FROM dbo.[변경감사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @변경감사_요청키;
        IF @변경감사ID IS NULL
        BEGIN
            INSERT INTO dbo.[변경감사] (
                [요청키],
                [대상종류],
                [대상참조],
                [이전판본],
                [이후판본],
                [처리자],
                [사유],
                [시각],
                [결과]
            )
            VALUES (
                @변경감사_요청키,
                @변경감사_대상종류,
                @변경감사_대상참조,
                @변경감사_이전판본,
                @변경감사_이후판본,
                @변경감사_처리자,
                @변경감사_사유,
                @변경감사_시각,
                @변경감사_결과
            );
            SET @변경감사ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [대상종류],
                   [대상참조],
                   [이전판본],
                   [이후판본],
                   [처리자],
                   [사유],
                   [시각],
                   [결과]
            FROM dbo.[변경감사] WHERE ID=@변경감사ID
            INTERSECT
            SELECT @변경감사_요청키,
                   @변경감사_대상종류,
                   @변경감사_대상참조,
                   @변경감사_이전판본,
                   @변경감사_이후판본,
                   @변경감사_처리자,
                   @변경감사_사유,
                   @변경감사_시각,
                   @변경감사_결과
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @휴가ID = NULL;
        SET @연차변동ID = NULL;
        SET @변경감사ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-126 · 본인 원장에 한해 사용과 복원을 반환한다. 잔액은 전체 변동 일수 합계다
CREATE OR ALTER PROCEDURE dbo.GL_P126_연차변동조회
    @실행주체 nvarchar(180),
    @연차변동_직원 bigint,
    @시작 date,
    @끝 date,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @연차변동_직원 IS NULL
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-126'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[직원],
               r.[휴가],
               r.[변동키],
               r.[변동일],
               r.[일수],
               r.[사유],
               r.[담당자]
        INTO #조회범위
        FROM dbo.[연차변동] AS r
        WHERE r.[직원] = @연차변동_직원
          AND r.[변동일] >= @시작
          AND r.[변동일] < @끝
          AND (r.직원=@본인);
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [직원],
               [휴가],
               [변동키],
               [변동일],
               [일수],
               [사유],
               [담당자]
        FROM #조회범위
        ORDER BY 변동일 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-127 · 실제 인계 증거를 확인한 항목만 완료시각을 둔다
CREATE OR ALTER PROCEDURE dbo.GL_P127_입퇴사항목확인
    @실행주체 nvarchar(180),
    @인사점검_직원 bigint,
    @인사점검_회차키 uniqueidentifier,
    @인사점검_구분 nvarchar(80),
    @인사점검_항목 nvarchar(80),
    @인사점검_담당자 bigint,
    @인사점검_완료시각 datetime2(3),
    @인사점검_근거참조 nvarchar(180),
    @인사점검_기대구분 nvarchar(80),
    @인사점검_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @인사점검ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @인사점검ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @인사점검_직원 IS NULL
        OR @인사점검_회차키 IS NULL
        OR @인사점검_구분 IS NULL OR LEN(@인사점검_구분) = 0
        OR @인사점검_항목 IS NULL OR LEN(@인사점검_항목) = 0
        OR @인사점검_담당자 IS NULL
        OR @인사점검_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-127'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @인사점검ID = ID
        FROM dbo.[인사점검] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @인사점검_직원 AND [회차키] = @인사점검_회차키 AND [항목] = @인사점검_항목;
        IF @인사점검ID IS NULL OR NOT EXISTS (
            SELECT [구분],
                   [담당자],
                   [완료시각],
                   [근거참조]
            FROM dbo.[인사점검] WHERE ID=@인사점검ID
            INTERSECT
            SELECT @인사점검_구분,
                   @인사점검_담당자,
                   @인사점검_완료시각,
                   @인사점검_근거참조
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @인사점검ID = NULL;




        -- 인사점검 반영
        SELECT @인사점검ID = ID
        FROM dbo.[인사점검] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @인사점검_직원 AND [회차키] = @인사점검_회차키 AND [항목] = @인사점검_항목;
        IF @인사점검ID IS NULL
        BEGIN
            IF @인사점검_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[인사점검] (
                [직원],
                [회차키],
                [구분],
                [항목],
                [담당자],
                [완료시각],
                [근거참조]
            )
            VALUES (
                @인사점검_직원,
                @인사점검_회차키,
                @인사점검_구분,
                @인사점검_항목,
                @인사점검_담당자,
                @인사점검_완료시각,
                @인사점검_근거참조
            );
            SET @인사점검ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [구분],
                   [담당자],
                   [완료시각],
                   [근거참조]
            FROM dbo.[인사점검] WHERE ID=@인사점검ID
            INTERSECT
            SELECT @인사점검_구분,
                   @인사점검_담당자,
                   @인사점검_완료시각,
                   @인사점검_근거참조
        )
        BEGIN
            IF @인사점검_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[인사점검]
            SET [구분] = @인사점검_구분,
                [담당자] = @인사점검_담당자,
                [완료시각] = @인사점검_완료시각,
                [근거참조] = @인사점검_근거참조
            WHERE ID = @인사점검ID AND EXISTS (SELECT [구분] INTERSECT SELECT @인사점검_기대구분);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @인사점검ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-128 · 허용된 계약서 자료와 직원별 적용일을 연결한다
CREATE OR ALTER PROCEDURE dbo.GL_P128_근로계약연결
    @실행주체 nvarchar(180),
    @근로계약_직원 bigint,
    @근로계약_적용일 date,
    @근로계약_판번호 int,
    @근로계약_자료 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @근로계약ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @근로계약ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @근로계약_직원 IS NULL
        OR @근로계약_적용일 IS NULL
        OR @근로계약_판번호 IS NULL
        OR @근로계약_자료 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-128'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @근로계약ID = ID
        FROM dbo.[근로계약] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @근로계약_직원 AND [적용일] = @근로계약_적용일 AND [판번호] = @근로계약_판번호;
        IF @근로계약ID IS NULL OR NOT EXISTS (
            SELECT [직원],
                   [적용일],
                   [판번호],
                   [자료]
            FROM dbo.[근로계약] WHERE ID=@근로계약ID
            INTERSECT
            SELECT @근로계약_직원,
                   @근로계약_적용일,
                   @근로계약_판번호,
                   @근로계약_자료
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @근로계약ID = NULL;




        -- 근로계약 반영
        SELECT @근로계약ID = ID
        FROM dbo.[근로계약] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @근로계약_직원 AND [적용일] = @근로계약_적용일 AND [판번호] = @근로계약_판번호;
        IF @근로계약ID IS NULL
        BEGIN
            INSERT INTO dbo.[근로계약] ([직원], [적용일], [판번호], [자료])
            VALUES (@근로계약_직원, @근로계약_적용일, @근로계약_판번호, @근로계약_자료);
            SET @근로계약ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [직원],
                   [적용일],
                   [판번호],
                   [자료]
            FROM dbo.[근로계약] WHERE ID=@근로계약ID
            INTERSECT
            SELECT @근로계약_직원,
                   @근로계약_적용일,
                   @근로계약_판번호,
                   @근로계약_자료
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @근로계약ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-129 · 시작일과 종료일이 달라도 실제 근무 구간을 유지한다
CREATE OR ALTER PROCEDURE dbo.GL_P129_근무구간반영
    @실행주체 nvarchar(180),
    @근무기록_직원 bigint,
    @근무기록_방송 bigint,
    @근무기록_시작시각 datetime2(3),
    @근무기록_종료시각 datetime2(3),
    @근무기록_기대방송 bigint,
    @근무기록_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @근무기록ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @근무기록ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @근무기록_직원 IS NULL
        OR @근무기록_시작시각 IS NULL
        OR @근무기록_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-129'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @근무기록ID = ID
        FROM dbo.[근무기록] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @근무기록_직원 AND [시작시각] = @근무기록_시작시각;
        IF @근무기록ID IS NULL OR NOT EXISTS (
            SELECT [방송],
                   [종료시각]
            FROM dbo.[근무기록] WHERE ID=@근무기록ID
            INTERSECT
            SELECT @근무기록_방송,
                   @근무기록_종료시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @근무기록ID = NULL;




        -- 근무기록 반영
        SELECT @근무기록ID = ID
        FROM dbo.[근무기록] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @근무기록_직원 AND [시작시각] = @근무기록_시작시각;
        IF @근무기록ID IS NULL
        BEGIN
            IF @근무기록_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[근무기록] ([직원], [방송], [시작시각], [종료시각])
            VALUES (@근무기록_직원, @근무기록_방송, @근무기록_시작시각, @근무기록_종료시각);
            SET @근무기록ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [방송],
                   [종료시각]
            FROM dbo.[근무기록] WHERE ID=@근무기록ID
            INTERSECT
            SELECT @근무기록_방송,
                   @근무기록_종료시각
        )
        BEGIN
            IF @근무기록_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[근무기록]
            SET [방송] = @근무기록_방송,
                [종료시각] = @근무기록_종료시각
            WHERE ID = @근무기록ID AND EXISTS (SELECT [방송] INTERSECT SELECT @근무기록_기대방송);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @근무기록ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-130 · 직원과 지급 월이 모두 일치해야 연결한다. 불일치는 공개하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P130_급여명세대조
    @실행주체 nvarchar(180),
    @급여대조_직원 bigint,
    @급여대조_지급월 date,
    @급여대조_명세 bigint,
    @급여대조_지급참조 nvarchar(180),
    @급여대조_원천직원키 nvarchar(180),
    @급여대조_원천지급월 date,
    @급여대조_상태 nvarchar(24),
    @급여대조_기대지급참조 nvarchar(180),
    @급여대조_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @급여대조ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @급여대조ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @급여대조_직원 IS NULL
        OR @급여대조_지급월 IS NULL
        OR @급여대조_명세 IS NULL
        OR @급여대조_지급참조 IS NULL OR LEN(@급여대조_지급참조) = 0
        OR @급여대조_원천직원키 IS NULL OR LEN(@급여대조_원천직원키) = 0
        OR @급여대조_원천지급월 IS NULL
        OR @급여대조_상태 IS NULL OR LEN(@급여대조_상태) = 0
        OR @급여대조_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-130'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @급여대조ID = ID
        FROM dbo.[급여대조] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @급여대조_직원 AND [지급월] = @급여대조_지급월 AND [명세] = @급여대조_명세;
        IF @급여대조ID IS NULL OR NOT EXISTS (
            SELECT [지급참조],
                   [원천직원키],
                   [원천지급월],
                   [상태]
            FROM dbo.[급여대조] WHERE ID=@급여대조ID
            INTERSECT
            SELECT @급여대조_지급참조,
                   @급여대조_원천직원키,
                   @급여대조_원천지급월,
                   @급여대조_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @급여대조ID = NULL;




        IF CASE WHEN (@급여대조_상태<>N'일치'
                OR (@급여대조_지급월=@급여대조_원천지급월
                AND @급여대조_원천직원키=CONVERT(nvarchar(180),@급여대조_직원))) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 급여대조 반영
        SELECT @급여대조ID = ID
        FROM dbo.[급여대조] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @급여대조_직원 AND [지급월] = @급여대조_지급월 AND [명세] = @급여대조_명세;
        IF @급여대조ID IS NULL
        BEGIN
            IF @급여대조_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[급여대조] (
                [직원],
                [지급월],
                [명세],
                [지급참조],
                [원천직원키],
                [원천지급월],
                [상태]
            )
            VALUES (
                @급여대조_직원,
                @급여대조_지급월,
                @급여대조_명세,
                @급여대조_지급참조,
                @급여대조_원천직원키,
                @급여대조_원천지급월,
                @급여대조_상태
            );
            SET @급여대조ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [지급참조],
                   [원천직원키],
                   [원천지급월],
                   [상태]
            FROM dbo.[급여대조] WHERE ID=@급여대조ID
            INTERSECT
            SELECT @급여대조_지급참조,
                   @급여대조_원천직원키,
                   @급여대조_원천지급월,
                   @급여대조_상태
        )
        BEGIN
            IF @급여대조_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[급여대조]
            SET [지급참조] = @급여대조_지급참조,
                [원천직원키] = @급여대조_원천직원키,
                [원천지급월] = @급여대조_원천지급월,
                [상태] = @급여대조_상태
            WHERE ID = @급여대조ID AND EXISTS (SELECT [지급참조] INTERSECT SELECT @급여대조_기대지급참조);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @급여대조ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-131 · 본인에게 일치 상태 명세의 자료 참조만 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P131_본인명세조회
    @실행주체 nvarchar(180),
    @급여대조_직원 bigint,
    @급여대조_지급월 date,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @급여대조_직원 IS NULL
        OR @급여대조_지급월 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-131'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[직원],
               r.[지급월],
               r.[명세],
               r.[원천지급월],
               r.[상태]
        INTO #조회범위
        FROM dbo.[급여대조] AS r
        WHERE r.[직원] = @급여대조_직원
          AND r.[지급월] = @급여대조_지급월
          AND (r.직원=@본인 AND r.상태=N'일치');
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [직원],
               [지급월],
               [명세],
               [원천지급월],
               [상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-132 · 직원과 회차를 구분해 평가자와 결과를 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P132_평가결과등록
    @실행주체 nvarchar(180),
    @개인평가_직원 bigint,
    @개인평가_회차키 nvarchar(80),
    @개인평가_평가자 bigint,
    @개인평가_결과 nvarchar(max),
    @개인평가_등록시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @개인평가ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @개인평가ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @개인평가_직원 IS NULL
        OR @개인평가_회차키 IS NULL OR LEN(@개인평가_회차키) = 0
        OR @개인평가_평가자 IS NULL
        OR @개인평가_결과 IS NULL OR LEN(@개인평가_결과) = 0
        OR @개인평가_등록시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-132'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @개인평가ID = ID
        FROM dbo.[개인평가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @개인평가_직원 AND [회차키] = @개인평가_회차키;
        IF @개인평가ID IS NULL OR NOT EXISTS (
            SELECT [직원],
                   [회차키],
                   [평가자],
                   [결과],
                   [등록시각]
            FROM dbo.[개인평가] WHERE ID=@개인평가ID
            INTERSECT
            SELECT @개인평가_직원,
                   @개인평가_회차키,
                   @개인평가_평가자,
                   @개인평가_결과,
                   @개인평가_등록시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @개인평가ID = NULL;




        -- 개인평가 반영
        SELECT @개인평가ID = ID
        FROM dbo.[개인평가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [직원] = @개인평가_직원 AND [회차키] = @개인평가_회차키;
        IF @개인평가ID IS NULL
        BEGIN
            INSERT INTO dbo.[개인평가] ([직원], [회차키], [평가자], [결과], [등록시각])
            VALUES (@개인평가_직원, @개인평가_회차키, @개인평가_평가자, @개인평가_결과, @개인평가_등록시각);
            SET @개인평가ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [직원],
                   [회차키],
                   [평가자],
                   [결과],
                   [등록시각]
            FROM dbo.[개인평가] WHERE ID=@개인평가ID
            INTERSECT
            SELECT @개인평가_직원,
                   @개인평가_회차키,
                   @개인평가_평가자,
                   @개인평가_결과,
                   @개인평가_등록시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @개인평가ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-133 · 본인의 평가만 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P133_본인평가조회
    @실행주체 nvarchar(180),
    @개인평가_직원 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @개인평가_직원 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-133'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[직원],
               r.[회차키],
               r.[평가자],
               r.[결과],
               r.[등록시각]
        INTO #조회범위
        FROM dbo.[개인평가] AS r
        WHERE r.[직원] = @개인평가_직원
          AND (r.직원=@본인);
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [직원],
               [회차키],
               [평가자],
               [결과],
               [등록시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-134 · 본인 평가에 신청 내용을 등록하고 처리 정보는 비운다
CREATE OR ALTER PROCEDURE dbo.GL_P134_평가이의신청
    @실행주체 nvarchar(180),
    @평가이의_평가 bigint,
    @평가이의_순번 int,
    @평가이의_신청시각 datetime2(3),
    @평가이의_신청내용 nvarchar(max),
    @평가이의_처리자 bigint,
    @평가이의_처리결과 nvarchar(max),
    @평가이의_처리시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @평가이의ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @평가이의ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @평가이의_평가 IS NULL
        OR @평가이의_순번 IS NULL
        OR @평가이의_신청시각 IS NULL
        OR @평가이의_신청내용 IS NULL OR LEN(@평가이의_신청내용) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-134'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @평가이의ID = ID
        FROM dbo.[평가이의] WITH (UPDLOCK, HOLDLOCK)
        WHERE [평가] = @평가이의_평가 AND [순번] = @평가이의_순번;
        IF @평가이의ID IS NULL OR NOT EXISTS (
            SELECT [평가],
                   [순번],
                   [신청시각],
                   [신청내용],
                   [처리자],
                   [처리결과],
                   [처리시각]
            FROM dbo.[평가이의] WHERE ID=@평가이의ID
            INTERSECT
            SELECT @평가이의_평가,
                   @평가이의_순번,
                   @평가이의_신청시각,
                   @평가이의_신청내용,
                   @평가이의_처리자,
                   @평가이의_처리결과,
                   @평가이의_처리시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @평가이의ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.개인평가 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@평가이의_평가
                AND 직원=@본인)
                AND @평가이의_처리시각 IS NULL) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 평가이의 반영
        SELECT @평가이의ID = ID
        FROM dbo.[평가이의] WITH (UPDLOCK, HOLDLOCK)
        WHERE [평가] = @평가이의_평가 AND [순번] = @평가이의_순번;
        IF @평가이의ID IS NULL
        BEGIN
            INSERT INTO dbo.[평가이의] (
                [평가],
                [순번],
                [신청시각],
                [신청내용],
                [처리자],
                [처리결과],
                [처리시각]
            )
            VALUES (
                @평가이의_평가,
                @평가이의_순번,
                @평가이의_신청시각,
                @평가이의_신청내용,
                @평가이의_처리자,
                @평가이의_처리결과,
                @평가이의_처리시각
            );
            SET @평가이의ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [평가],
                   [순번],
                   [신청시각],
                   [신청내용],
                   [처리자],
                   [처리결과],
                   [처리시각]
            FROM dbo.[평가이의] WHERE ID=@평가이의ID
            INTERSECT
            SELECT @평가이의_평가,
                   @평가이의_순번,
                   @평가이의_신청시각,
                   @평가이의_신청내용,
                   @평가이의_처리자,
                   @평가이의_처리결과,
                   @평가이의_처리시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @평가이의ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-135 · 미처리 신청에만 담당자와 결과를 확정한다
CREATE OR ALTER PROCEDURE dbo.GL_P135_이의결과기록
    @실행주체 nvarchar(180),
    @평가이의_ID bigint,
    @평가이의_처리자 bigint,
    @평가이의_처리결과 nvarchar(max),
    @평가이의_처리시각 datetime2(3),
    @평가이의_기대처리자 bigint,
    @변경감사_요청키 uniqueidentifier,
    @변경감사_대상종류 nvarchar(80),
    @변경감사_대상참조 nvarchar(180),
    @변경감사_이전판본 nvarchar(180),
    @변경감사_이후판본 nvarchar(180),
    @변경감사_처리자 bigint,
    @변경감사_사유 nvarchar(max),
    @변경감사_시각 datetime2(3),
    @변경감사_결과 nvarchar(80),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @평가이의ID bigint OUTPUT,
    @변경감사ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @평가이의ID = NULL;
    SET @변경감사ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @평가이의_ID IS NULL
        OR @변경감사_요청키 IS NULL
        OR @변경감사_대상종류 IS NULL OR LEN(@변경감사_대상종류) = 0
        OR @변경감사_대상참조 IS NULL OR LEN(@변경감사_대상참조) = 0
        OR @변경감사_처리자 IS NULL
        OR @변경감사_사유 IS NULL OR LEN(@변경감사_사유) = 0
        OR @변경감사_시각 IS NULL
        OR @변경감사_결과 IS NULL OR LEN(@변경감사_결과) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-135'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @평가이의ID = ID
        FROM dbo.[평가이의] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @평가이의_ID;
        IF @평가이의ID IS NULL OR NOT EXISTS (
            SELECT [처리자],
                   [처리결과],
                   [처리시각]
            FROM dbo.[평가이의] WHERE ID=@평가이의ID
            INTERSECT
            SELECT @평가이의_처리자,
                   @평가이의_처리결과,
                   @평가이의_처리시각
        ) SET @일치 = 0;
        SELECT @변경감사ID = ID
        FROM dbo.[변경감사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @변경감사_요청키;
        IF @변경감사ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [대상종류],
                   [대상참조],
                   [이전판본],
                   [이후판본],
                   [처리자],
                   [사유],
                   [시각],
                   [결과]
            FROM dbo.[변경감사] WHERE ID=@변경감사ID
            INTERSECT
            SELECT @변경감사_요청키,
                   @변경감사_대상종류,
                   @변경감사_대상참조,
                   @변경감사_이전판본,
                   @변경감사_이후판본,
                   @변경감사_처리자,
                   @변경감사_사유,
                   @변경감사_시각,
                   @변경감사_결과
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @평가이의ID = NULL;
        SET @변경감사ID = NULL;




        IF CASE WHEN (@평가이의_처리자=@본인
                AND @평가이의_처리시각 IS NOT NULL
                AND EXISTS(SELECT 1
                FROM dbo.평가이의 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@평가이의_ID
                AND 처리시각 IS NULL)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 평가이의 반영
        SELECT @평가이의ID = ID
        FROM dbo.[평가이의] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @평가이의_ID;
        IF @평가이의ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [처리자],
                   [처리결과],
                   [처리시각]
            FROM dbo.[평가이의] WHERE ID=@평가이의ID
            INTERSECT
            SELECT @평가이의_처리자,
                   @평가이의_처리결과,
                   @평가이의_처리시각
        )
        BEGIN
            UPDATE dbo.[평가이의]
            SET [처리자] = @평가이의_처리자,
                [처리결과] = @평가이의_처리결과,
                [처리시각] = @평가이의_처리시각
            WHERE ID = @평가이의ID AND EXISTS (SELECT [처리자] INTERSECT SELECT @평가이의_기대처리자);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 변경감사 반영
        SELECT @변경감사ID = ID
        FROM dbo.[변경감사] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @변경감사_요청키;
        IF @변경감사ID IS NULL
        BEGIN
            INSERT INTO dbo.[변경감사] (
                [요청키],
                [대상종류],
                [대상참조],
                [이전판본],
                [이후판본],
                [처리자],
                [사유],
                [시각],
                [결과]
            )
            VALUES (
                @변경감사_요청키,
                @변경감사_대상종류,
                @변경감사_대상참조,
                @변경감사_이전판본,
                @변경감사_이후판본,
                @변경감사_처리자,
                @변경감사_사유,
                @변경감사_시각,
                @변경감사_결과
            );
            SET @변경감사ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [대상종류],
                   [대상참조],
                   [이전판본],
                   [이후판본],
                   [처리자],
                   [사유],
                   [시각],
                   [결과]
            FROM dbo.[변경감사] WHERE ID=@변경감사ID
            INTERSECT
            SELECT @변경감사_요청키,
                   @변경감사_대상종류,
                   @변경감사_대상참조,
                   @변경감사_이전판본,
                   @변경감사_이후판본,
                   @변경감사_처리자,
                   @변경감사_사유,
                   @변경감사_시각,
                   @변경감사_결과
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @평가이의ID = NULL;
        SET @변경감사ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-136 · 조회수와 구독자 수의 동일 시점 표본만 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P136_채널관측기록
    @실행주체 nvarchar(180),
    @채널관측_채널 bigint,
    @채널관측_관측시각 datetime2(3),
    @채널관측_조회수 bigint,
    @채널관측_구독자수 bigint,
    @채널관측_원천참조 nvarchar(180),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @채널관측ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @채널관측ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @채널관측_채널 IS NULL
        OR @채널관측_관측시각 IS NULL
        OR @채널관측_조회수 IS NULL
        OR @채널관측_구독자수 IS NULL
        OR @채널관측_원천참조 IS NULL OR LEN(@채널관측_원천참조) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-136'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @채널관측ID = ID
        FROM dbo.[채널관측] WITH (UPDLOCK, HOLDLOCK)
        WHERE [채널] = @채널관측_채널 AND [관측시각] = @채널관측_관측시각;
        IF @채널관측ID IS NULL OR NOT EXISTS (
            SELECT [채널],
                   [관측시각],
                   [조회수],
                   [구독자수],
                   [원천참조]
            FROM dbo.[채널관측] WHERE ID=@채널관측ID
            INTERSECT
            SELECT @채널관측_채널,
                   @채널관측_관측시각,
                   @채널관측_조회수,
                   @채널관측_구독자수,
                   @채널관측_원천참조
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @채널관측ID = NULL;




        -- 채널관측 반영
        SELECT @채널관측ID = ID
        FROM dbo.[채널관측] WITH (UPDLOCK, HOLDLOCK)
        WHERE [채널] = @채널관측_채널 AND [관측시각] = @채널관측_관측시각;
        IF @채널관측ID IS NULL
        BEGIN
            INSERT INTO dbo.[채널관측] ([채널], [관측시각], [조회수], [구독자수], [원천참조])
            VALUES (
                @채널관측_채널,
                @채널관측_관측시각,
                @채널관측_조회수,
                @채널관측_구독자수,
                @채널관측_원천참조
            );
            SET @채널관측ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [채널],
                   [관측시각],
                   [조회수],
                   [구독자수],
                   [원천참조]
            FROM dbo.[채널관측] WHERE ID=@채널관측ID
            INTERSECT
            SELECT @채널관측_채널,
                   @채널관측_관측시각,
                   @채널관측_조회수,
                   @채널관측_구독자수,
                   @채널관측_원천참조
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @채널관측ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-137 · 시작과 종료 관측값의 차이를 비교할 수 있게 원천 시점을 제공한다
CREATE OR ALTER PROCEDURE dbo.GL_P137_채널실적조회
    @실행주체 nvarchar(180),
    @채널관측_채널 bigint,
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @채널관측_채널 IS NULL
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-137'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[채널],
               r.[관측시각],
               r.[조회수],
               r.[구독자수],
               r.[원천참조]
        INTO #조회범위
        FROM dbo.[채널관측] AS r
        WHERE r.[채널] = @채널관측_채널
          AND r.[관측시각] >= @시작
          AND r.[관측시각] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [채널],
               [관측시각],
               [조회수],
               [구독자수],
               [원천참조]
        FROM #조회범위
        ORDER BY 관측시각 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-138 · 영상별 시작·완료·납기를 대조하고 완료시각이 납기 이하인 경우만 준수로 본다
CREATE OR ALTER PROCEDURE dbo.GL_P138_제작기간조회
    @실행주체 nvarchar(180),
    @영상_기획자 bigint,
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @영상_기획자 IS NULL
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-138'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[업무],
               r.[기획자],
               r.[목적],
               r.[원본],
               r.[대본],
               r.[제작시작],
               r.[납기],
               r.[게시예정],
               r.[편집완료]
        INTO #조회범위
        FROM dbo.[영상] AS r
        WHERE r.[기획자] = @영상_기획자
          AND r.[제작시작] >= @시작
          AND r.[제작시작] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [업무],
               [기획자],
               [목적],
               [원본],
               [대본],
               [제작시작],
               [납기],
               [게시예정],
               [편집완료]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-139 · 산식과 단위를 새 판본으로 보관하고 수식 문자열은 실행하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P139_지표산식개정
    @실행주체 nvarchar(180),
    @지표정의_지표코드 nvarchar(80),
    @지표정의_판번호 int,
    @지표정의_지표명 nvarchar(160),
    @지표정의_단위 nvarchar(80),
    @지표정의_집계방식 nvarchar(80),
    @지표정의_산식 nvarchar(max),
    @지표정의_적용일 date,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @지표정의ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @지표정의ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @지표정의_지표코드 IS NULL OR LEN(@지표정의_지표코드) = 0
        OR @지표정의_판번호 IS NULL
        OR @지표정의_지표명 IS NULL OR LEN(@지표정의_지표명) = 0
        OR @지표정의_단위 IS NULL OR LEN(@지표정의_단위) = 0
        OR @지표정의_집계방식 IS NULL OR LEN(@지표정의_집계방식) = 0
        OR @지표정의_산식 IS NULL OR LEN(@지표정의_산식) = 0
        OR @지표정의_적용일 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-139'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @지표정의ID = ID
        FROM dbo.[지표정의] WITH (UPDLOCK, HOLDLOCK)
        WHERE [지표코드] = @지표정의_지표코드 AND [판번호] = @지표정의_판번호;
        IF @지표정의ID IS NULL OR NOT EXISTS (
            SELECT [지표코드],
                   [판번호],
                   [지표명],
                   [단위],
                   [집계방식],
                   [산식],
                   [적용일]
            FROM dbo.[지표정의] WHERE ID=@지표정의ID
            INTERSECT
            SELECT @지표정의_지표코드,
                   @지표정의_판번호,
                   @지표정의_지표명,
                   @지표정의_단위,
                   @지표정의_집계방식,
                   @지표정의_산식,
                   @지표정의_적용일
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @지표정의ID = NULL;




        -- 지표정의 반영
        SELECT @지표정의ID = ID
        FROM dbo.[지표정의] WITH (UPDLOCK, HOLDLOCK)
        WHERE [지표코드] = @지표정의_지표코드 AND [판번호] = @지표정의_판번호;
        IF @지표정의ID IS NULL
        BEGIN
            INSERT INTO dbo.[지표정의] (
                [지표코드],
                [판번호],
                [지표명],
                [단위],
                [집계방식],
                [산식],
                [적용일]
            )
            VALUES (
                @지표정의_지표코드,
                @지표정의_판번호,
                @지표정의_지표명,
                @지표정의_단위,
                @지표정의_집계방식,
                @지표정의_산식,
                @지표정의_적용일
            );
            SET @지표정의ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [지표코드],
                   [판번호],
                   [지표명],
                   [단위],
                   [집계방식],
                   [산식],
                   [적용일]
            FROM dbo.[지표정의] WHERE ID=@지표정의ID
            INTERSECT
            SELECT @지표정의_지표코드,
                   @지표정의_판번호,
                   @지표정의_지표명,
                   @지표정의_단위,
                   @지표정의_집계방식,
                   @지표정의_산식,
                   @지표정의_적용일
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @지표정의ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-140 · 허용 채널의 지표별 기준월과 변경 판본을 고정한다
CREATE OR ALTER PROCEDURE dbo.GL_P140_월목표변경
    @실행주체 nvarchar(180),
    @월목표_채널 bigint,
    @월목표_지표 bigint,
    @월목표_기준월 date,
    @월목표_판번호 int,
    @월목표_목표값 decimal(28,10),
    @월목표_변경자 bigint,
    @월목표_변경시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @월목표ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @월목표ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @월목표_채널 IS NULL
        OR @월목표_지표 IS NULL
        OR @월목표_기준월 IS NULL
        OR @월목표_판번호 IS NULL
        OR @월목표_목표값 IS NULL
        OR @월목표_변경자 IS NULL
        OR @월목표_변경시각 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-140'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @월목표ID = ID
        FROM dbo.[월목표] WITH (UPDLOCK, HOLDLOCK)
        WHERE [채널] = @월목표_채널 AND [지표] = @월목표_지표 AND [기준월] = @월목표_기준월 AND [판번호] = @월목표_판번호;
        IF @월목표ID IS NULL OR NOT EXISTS (
            SELECT [채널],
                   [지표],
                   [기준월],
                   [판번호],
                   [목표값],
                   [변경자],
                   [변경시각]
            FROM dbo.[월목표] WHERE ID=@월목표ID
            INTERSECT
            SELECT @월목표_채널,
                   @월목표_지표,
                   @월목표_기준월,
                   @월목표_판번호,
                   @월목표_목표값,
                   @월목표_변경자,
                   @월목표_변경시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @월목표ID = NULL;




        -- 월목표 반영
        SELECT @월목표ID = ID
        FROM dbo.[월목표] WITH (UPDLOCK, HOLDLOCK)
        WHERE [채널] = @월목표_채널 AND [지표] = @월목표_지표 AND [기준월] = @월목표_기준월 AND [판번호] = @월목표_판번호;
        IF @월목표ID IS NULL
        BEGIN
            INSERT INTO dbo.[월목표] (
                [채널],
                [지표],
                [기준월],
                [판번호],
                [목표값],
                [변경자],
                [변경시각]
            )
            VALUES (
                @월목표_채널,
                @월목표_지표,
                @월목표_기준월,
                @월목표_판번호,
                @월목표_목표값,
                @월목표_변경자,
                @월목표_변경시각
            );
            SET @월목표ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [채널],
                   [지표],
                   [기준월],
                   [판번호],
                   [목표값],
                   [변경자],
                   [변경시각]
            FROM dbo.[월목표] WHERE ID=@월목표ID
            INTERSECT
            SELECT @월목표_채널,
                   @월목표_지표,
                   @월목표_기준월,
                   @월목표_판번호,
                   @월목표_목표값,
                   @월목표_변경자,
                   @월목표_변경시각
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @월목표ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-141 · 지표별 적용 판본과 과거 목표를 대조한다
CREATE OR ALTER PROCEDURE dbo.GL_P141_목표이력조회
    @실행주체 nvarchar(180),
    @월목표_채널 bigint,
    @월목표_기준월 date,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @월목표_채널 IS NULL
        OR @월목표_기준월 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-141'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[채널],
               r.[지표],
               r.[기준월],
               r.[판번호],
               r.[목표값],
               r.[변경자],
               r.[변경시각]
        INTO #조회범위
        FROM dbo.[월목표] AS r
        WHERE r.[채널] = @월목표_채널
          AND r.[기준월] = @월목표_기준월;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [채널],
               [지표],
               [기준월],
               [판번호],
               [목표값],
               [변경자],
               [변경시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-142 · 미달 원인을 새 과제와 연결하고 진행 상태는 과제에서 관리한다
CREATE OR ALTER PROCEDURE dbo.GL_P142_미달업무생성
    @실행주체 nvarchar(180),
    @업무요청_요청키 uniqueidentifier,
    @업무요청_요청자 bigint,
    @업무요청_담당자 bigint,
    @업무요청_제목 nvarchar(500),
    @업무요청_내용 nvarchar(max),
    @업무요청_기한 datetime2(3),
    @업무요청_상태 nvarchar(24),
    @미달대응_목표 bigint,
    @미달대응_원인 nvarchar(max),
    @미달대응_기준일 date,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @업무요청ID bigint OUTPUT,
    @미달대응ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @업무요청ID = NULL;
    SET @미달대응ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @업무요청_요청키 IS NULL
        OR @업무요청_요청자 IS NULL
        OR @업무요청_제목 IS NULL OR LEN(@업무요청_제목) = 0
        OR @업무요청_내용 IS NULL OR LEN(@업무요청_내용) = 0
        OR @업무요청_기한 IS NULL
        OR @업무요청_상태 IS NULL OR LEN(@업무요청_상태) = 0
        OR @미달대응_목표 IS NULL
        OR @미달대응_원인 IS NULL OR LEN(@미달대응_원인) = 0
        OR @미달대응_기준일 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-142'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @업무요청_요청키;
        IF @업무요청ID IS NULL OR NOT EXISTS (
            SELECT [요청키],
                   [요청자],
                   [담당자],
                   [제목],
                   [내용],
                   [기한],
                   [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_요청키,
                   @업무요청_요청자,
                   @업무요청_담당자,
                   @업무요청_제목,
                   @업무요청_내용,
                   @업무요청_기한,
                   @업무요청_상태
        ) SET @일치 = 0;
        SELECT @미달대응ID = ID
        FROM dbo.[미달대응] WITH (UPDLOCK, HOLDLOCK)
        WHERE [목표] = @미달대응_목표 AND [업무] = @업무요청ID;
        IF @미달대응ID IS NULL OR NOT EXISTS (
            SELECT [목표],
                   [업무],
                   [원인],
                   [기준일]
            FROM dbo.[미달대응] WHERE ID=@미달대응ID
            INTERSECT
            SELECT @미달대응_목표,
                   @업무요청ID,
                   @미달대응_원인,
                   @미달대응_기준일
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @업무요청ID = NULL;
        SET @미달대응ID = NULL;




        -- 업무요청 반영
        SELECT @업무요청ID = ID
        FROM dbo.[업무요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [요청키] = @업무요청_요청키;
        IF @업무요청ID IS NULL
        BEGIN
            INSERT INTO dbo.[업무요청] (
                [요청키],
                [요청자],
                [담당자],
                [제목],
                [내용],
                [기한],
                [상태]
            )
            VALUES (
                @업무요청_요청키,
                @업무요청_요청자,
                @업무요청_담당자,
                @업무요청_제목,
                @업무요청_내용,
                @업무요청_기한,
                @업무요청_상태
            );
            SET @업무요청ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [요청키],
                   [요청자],
                   [담당자],
                   [제목],
                   [내용],
                   [기한],
                   [상태]
            FROM dbo.[업무요청] WHERE ID=@업무요청ID
            INTERSECT
            SELECT @업무요청_요청키,
                   @업무요청_요청자,
                   @업무요청_담당자,
                   @업무요청_제목,
                   @업무요청_내용,
                   @업무요청_기한,
                   @업무요청_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 미달대응 반영
        SELECT @미달대응ID = ID
        FROM dbo.[미달대응] WITH (UPDLOCK, HOLDLOCK)
        WHERE [목표] = @미달대응_목표 AND [업무] = @업무요청ID;
        IF @미달대응ID IS NULL
        BEGIN
            INSERT INTO dbo.[미달대응] ([목표], [업무], [원인], [기준일])
            VALUES (@미달대응_목표, @업무요청ID, @미달대응_원인, @미달대응_기준일);
            SET @미달대응ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [목표],
                   [업무],
                   [원인],
                   [기준일]
            FROM dbo.[미달대응] WHERE ID=@미달대응ID
            INTERSECT
            SELECT @미달대응_목표,
                   @업무요청ID,
                   @미달대응_원인,
                   @미달대응_기준일
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @업무요청ID = NULL;
        SET @미달대응ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-143 · 분기와 통화가 같은 항목에 배정액을 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P143_분기예산저장
    @실행주체 nvarchar(180),
    @제작예산_연도 int,
    @제작예산_분기 int,
    @제작예산_항목 nvarchar(80),
    @제작예산_진행자 bigint,
    @제작예산_배정액 decimal(19,4),
    @제작예산_통화 nvarchar(80),
    @제작예산_기대배정액 decimal(19,4),
    @제작예산_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @제작예산ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @제작예산ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @제작예산_연도 IS NULL
        OR @제작예산_분기 IS NULL
        OR @제작예산_항목 IS NULL OR LEN(@제작예산_항목) = 0
        OR @제작예산_진행자 IS NULL
        OR @제작예산_배정액 IS NULL
        OR @제작예산_통화 IS NULL OR LEN(@제작예산_통화) = 0
        OR @제작예산_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-143'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @제작예산ID = ID
        FROM dbo.[제작예산] WITH (UPDLOCK, HOLDLOCK)
       
                WHERE [연도] = @제작예산_연도
                AND [분기] = @제작예산_분기
                AND [항목] = @제작예산_항목
                AND [진행자] = @제작예산_진행자
                AND [통화] = @제작예산_통화;
        IF @제작예산ID IS NULL OR NOT EXISTS (
            SELECT [배정액]
            FROM dbo.[제작예산] WHERE ID=@제작예산ID
            INTERSECT
            SELECT @제작예산_배정액
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @제작예산ID = NULL;




        -- 제작예산 반영
        SELECT @제작예산ID = ID
        FROM dbo.[제작예산] WITH (UPDLOCK, HOLDLOCK)
       
                WHERE [연도] = @제작예산_연도
                AND [분기] = @제작예산_분기
                AND [항목] = @제작예산_항목
                AND [진행자] = @제작예산_진행자
                AND [통화] = @제작예산_통화;
        IF @제작예산ID IS NULL
        BEGIN
            IF @제작예산_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[제작예산] ([연도], [분기], [항목], [진행자], [배정액], [통화])
            VALUES (
                @제작예산_연도,
                @제작예산_분기,
                @제작예산_항목,
                @제작예산_진행자,
                @제작예산_배정액,
                @제작예산_통화
            );
            SET @제작예산ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [배정액]
            FROM dbo.[제작예산] WHERE ID=@제작예산ID
            INTERSECT
            SELECT @제작예산_배정액
        )
        BEGIN
            IF @제작예산_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[제작예산]
            SET [배정액] = @제작예산_배정액
            WHERE ID = @제작예산ID AND EXISTS (SELECT [배정액] INTERSECT SELECT @제작예산_기대배정액);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @제작예산ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-144 · 시나리오의 조건과 추정액을 원장과 별도로 보존한다
CREATE OR ALTER PROCEDURE dbo.GL_P144_매출전망등록
    @실행주체 nvarchar(180),
    @매출전망_시나리오키 uniqueidentifier,
    @매출전망_기준시각 datetime2(3),
    @매출전망_시작일 date,
    @매출전망_종료일 date,
    @매출전망_가정 nvarchar(max),
    @매출전망_추정액 decimal(19,4),
    @매출전망_통화 nvarchar(80),
    @매출전망_작성자 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @매출전망ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @매출전망ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @매출전망_시나리오키 IS NULL
        OR @매출전망_기준시각 IS NULL
        OR @매출전망_시작일 IS NULL
        OR @매출전망_종료일 IS NULL
        OR @매출전망_가정 IS NULL OR LEN(@매출전망_가정) = 0
        OR @매출전망_추정액 IS NULL
        OR @매출전망_통화 IS NULL OR LEN(@매출전망_통화) = 0
        OR @매출전망_작성자 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-144'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @매출전망ID = ID
        FROM dbo.[매출전망] WITH (UPDLOCK, HOLDLOCK)
        WHERE [시나리오키] = @매출전망_시나리오키;
        IF @매출전망ID IS NULL OR NOT EXISTS (
            SELECT [시나리오키],
                   [기준시각],
                   [시작일],
                   [종료일],
                   [가정],
                   [추정액],
                   [통화],
                   [작성자]
            FROM dbo.[매출전망] WHERE ID=@매출전망ID
            INTERSECT
            SELECT @매출전망_시나리오키,
                   @매출전망_기준시각,
                   @매출전망_시작일,
                   @매출전망_종료일,
                   @매출전망_가정,
                   @매출전망_추정액,
                   @매출전망_통화,
                   @매출전망_작성자
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @매출전망ID = NULL;




        -- 매출전망 반영
        SELECT @매출전망ID = ID
        FROM dbo.[매출전망] WITH (UPDLOCK, HOLDLOCK)
        WHERE [시나리오키] = @매출전망_시나리오키;
        IF @매출전망ID IS NULL
        BEGIN
            INSERT INTO dbo.[매출전망] (
                [시나리오키],
                [기준시각],
                [시작일],
                [종료일],
                [가정],
                [추정액],
                [통화],
                [작성자]
            )
            VALUES (
                @매출전망_시나리오키,
                @매출전망_기준시각,
                @매출전망_시작일,
                @매출전망_종료일,
                @매출전망_가정,
                @매출전망_추정액,
                @매출전망_통화,
                @매출전망_작성자
            );
            SET @매출전망ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [시나리오키],
                   [기준시각],
                   [시작일],
                   [종료일],
                   [가정],
                   [추정액],
                   [통화],
                   [작성자]
            FROM dbo.[매출전망] WHERE ID=@매출전망ID
            INTERSECT
            SELECT @매출전망_시나리오키,
                   @매출전망_기준시각,
                   @매출전망_시작일,
                   @매출전망_종료일,
                   @매출전망_가정,
                   @매출전망_추정액,
                   @매출전망_통화,
                   @매출전망_작성자
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @매출전망ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-145 · 동일 통화의 기간별 가정을 비교한다
CREATE OR ALTER PROCEDURE dbo.GL_P145_전망비교조회
    @실행주체 nvarchar(180),
    @매출전망_통화 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @매출전망_통화 IS NULL OR LEN(@매출전망_통화) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-145'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[시나리오키],
               r.[기준시각],
               r.[시작일],
               r.[종료일],
               r.[가정],
               r.[추정액],
               r.[통화],
               r.[작성자]
        INTO #조회범위
        FROM dbo.[매출전망] AS r
        WHERE r.[통화] = @매출전망_통화;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [시나리오키],
               [기준시각],
               [시작일],
               [종료일],
               [가정],
               [추정액],
               [통화],
               [작성자]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-146 · 신고 또는 자동 감지 근거로 장애를 연다. 자동 감지 시 신고자를 비운다
CREATE OR ALTER PROCEDURE dbo.GL_P146_장애신고접수
    @실행주체 nvarchar(180),
    @장애_접수키 uniqueidentifier,
    @장애_신고자 bigint,
    @장애_담당자 bigint,
    @장애_실행 bigint,
    @장애_연결키 nvarchar(180),
    @장애_발견시각 datetime2(3),
    @장애_영향 nvarchar(max),
    @장애_상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @장애ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @장애ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @장애_접수키 IS NULL
        OR @장애_발견시각 IS NULL
        OR @장애_영향 IS NULL OR LEN(@장애_영향) = 0
        OR @장애_상태 IS NULL OR LEN(@장애_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-146'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @장애ID = ID
        FROM dbo.[장애] WITH (UPDLOCK, HOLDLOCK)
        WHERE [접수키] = @장애_접수키;
        IF @장애ID IS NULL OR NOT EXISTS (
            SELECT [접수키],
                   [신고자],
                   [담당자],
                   [실행],
                   [연결키],
                   [발견시각],
                   [영향],
                   [상태]
            FROM dbo.[장애] WHERE ID=@장애ID
            INTERSECT
            SELECT @장애_접수키,
                   @장애_신고자,
                   @장애_담당자,
                   @장애_실행,
                   @장애_연결키,
                   @장애_발견시각,
                   @장애_영향,
                   @장애_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @장애ID = NULL;




        -- 장애 반영
        SELECT @장애ID = ID
        FROM dbo.[장애] WITH (UPDLOCK, HOLDLOCK)
        WHERE [접수키] = @장애_접수키;
        IF @장애ID IS NULL
        BEGIN
            INSERT INTO dbo.[장애] (
                [접수키],
                [신고자],
                [담당자],
                [실행],
                [연결키],
                [발견시각],
                [영향],
                [상태]
            )
            VALUES (
                @장애_접수키,
                @장애_신고자,
                @장애_담당자,
                @장애_실행,
                @장애_연결키,
                @장애_발견시각,
                @장애_영향,
                @장애_상태
            );
            SET @장애ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [접수키],
                   [신고자],
                   [담당자],
                   [실행],
                   [연결키],
                   [발견시각],
                   [영향],
                   [상태]
            FROM dbo.[장애] WHERE ID=@장애ID
            INTERSECT
            SELECT @장애_접수키,
                   @장애_신고자,
                   @장애_담당자,
                   @장애_실행,
                   @장애_연결키,
                   @장애_발견시각,
                   @장애_영향,
                   @장애_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @장애ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-147 · 조치 내용을 추가한다. 누락 미확인 또는 잔존 건이 있으면 복구를 확정하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P147_장애조치확정
    @실행주체 nvarchar(180),
    @장애조치_장애 bigint,
    @장애조치_순번 int,
    @장애조치_처리자 bigint,
    @장애조치_시각 datetime2(3),
    @장애조치_내용 nvarchar(max),
    @장애조치_누락건수 int,
    @장애조치_응답밀리초 int,
    @장애조치_초당처리량 decimal(28,10),
    @장애조치_대기밀리초 int,
    @장애_ID bigint,
    @장애_담당자 bigint,
    @장애_상태 nvarchar(24),
    @장애_기대담당자 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @장애조치ID bigint OUTPUT,
    @장애ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @장애조치ID = NULL;
    SET @장애ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @장애조치_장애 IS NULL
        OR @장애조치_순번 IS NULL
        OR @장애조치_처리자 IS NULL
        OR @장애조치_시각 IS NULL
        OR @장애조치_내용 IS NULL OR LEN(@장애조치_내용) = 0
        OR @장애_ID IS NULL
        OR @장애_상태 IS NULL OR LEN(@장애_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-147'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @장애조치ID = ID
        FROM dbo.[장애조치] WITH (UPDLOCK, HOLDLOCK)
        WHERE [장애] = @장애조치_장애 AND [순번] = @장애조치_순번;
        IF @장애조치ID IS NULL OR NOT EXISTS (
            SELECT [장애],
                   [순번],
                   [처리자],
                   [시각],
                   [내용],
                   [누락건수],
                   [응답밀리초],
                   [초당처리량],
                   [대기밀리초]
            FROM dbo.[장애조치] WHERE ID=@장애조치ID
            INTERSECT
            SELECT @장애조치_장애,
                   @장애조치_순번,
                   @장애조치_처리자,
                   @장애조치_시각,
                   @장애조치_내용,
                   @장애조치_누락건수,
                   @장애조치_응답밀리초,
                   @장애조치_초당처리량,
                   @장애조치_대기밀리초
        ) SET @일치 = 0;
        SELECT @장애ID = ID
        FROM dbo.[장애] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @장애_ID;
        IF @장애ID IS NULL OR NOT EXISTS (
            SELECT [상태],
                   [담당자]
            FROM dbo.[장애] WHERE ID=@장애ID
            INTERSECT
            SELECT @장애_상태,
                   @장애_담당자
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @장애조치ID = NULL;
        SET @장애ID = NULL;




        IF CASE WHEN (@장애조치_장애=@장애_ID AND (@장애_상태<>N'복구' OR @장애조치_누락건수=0)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 장애조치 반영
        SELECT @장애조치ID = ID
        FROM dbo.[장애조치] WITH (UPDLOCK, HOLDLOCK)
        WHERE [장애] = @장애조치_장애 AND [순번] = @장애조치_순번;
        IF @장애조치ID IS NULL
        BEGIN
            INSERT INTO dbo.[장애조치] (
                [장애],
                [순번],
                [처리자],
                [시각],
                [내용],
                [누락건수],
                [응답밀리초],
                [초당처리량],
                [대기밀리초]
            )
            VALUES (
                @장애조치_장애,
                @장애조치_순번,
                @장애조치_처리자,
                @장애조치_시각,
                @장애조치_내용,
                @장애조치_누락건수,
                @장애조치_응답밀리초,
                @장애조치_초당처리량,
                @장애조치_대기밀리초
            );
            SET @장애조치ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [장애],
                   [순번],
                   [처리자],
                   [시각],
                   [내용],
                   [누락건수],
                   [응답밀리초],
                   [초당처리량],
                   [대기밀리초]
            FROM dbo.[장애조치] WHERE ID=@장애조치ID
            INTERSECT
            SELECT @장애조치_장애,
                   @장애조치_순번,
                   @장애조치_처리자,
                   @장애조치_시각,
                   @장애조치_내용,
                   @장애조치_누락건수,
                   @장애조치_응답밀리초,
                   @장애조치_초당처리량,
                   @장애조치_대기밀리초
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 장애 반영
        SELECT @장애ID = ID
        FROM dbo.[장애] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @장애_ID;
        IF @장애ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태],
                   [담당자]
            FROM dbo.[장애] WHERE ID=@장애ID
            INTERSECT
            SELECT @장애_상태,
                   @장애_담당자
        )
        BEGIN
            UPDATE dbo.[장애]
            SET [상태] = @장애_상태,
                [담당자] = @장애_담당자
            WHERE ID = @장애ID AND EXISTS (SELECT [담당자] INTERSECT SELECT @장애_기대담당자);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @장애조치ID = NULL;
        SET @장애ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-148 · 비용 종류의 통화와 기간, 인증 종류의 만료시각을 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P148_운영한도설정
    @실행주체 nvarchar(180),
    @운영기준_연동키 nvarchar(80),
    @운영기준_종류 nvarchar(80),
    @운영기준_시작일 date,
    @운영기준_종료일 date,
    @운영기준_비용한도 decimal(19,4),
    @운영기준_통화 nvarchar(80),
    @운영기준_인증만료시각 datetime2(3),
    @운영기준_기대종료일 date,
    @운영기준_신규 bit,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @운영기준ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @운영기준ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @운영기준_연동키 IS NULL OR LEN(@운영기준_연동키) = 0
        OR @운영기준_종류 IS NULL OR LEN(@운영기준_종류) = 0
        OR @운영기준_시작일 IS NULL
        OR @운영기준_신규 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-148'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @운영기준ID = ID
        FROM dbo.[운영기준] WITH (UPDLOCK, HOLDLOCK)
        WHERE [연동키] = @운영기준_연동키 AND [종류] = @운영기준_종류 AND [시작일] = @운영기준_시작일;
        IF @운영기준ID IS NULL OR NOT EXISTS (
            SELECT [종료일],
                   [비용한도],
                   [통화],
                   [인증만료시각]
            FROM dbo.[운영기준] WHERE ID=@운영기준ID
            INTERSECT
            SELECT @운영기준_종료일,
                   @운영기준_비용한도,
                   @운영기준_통화,
                   @운영기준_인증만료시각
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @운영기준ID = NULL;




        -- 운영기준 반영
        SELECT @운영기준ID = ID
        FROM dbo.[운영기준] WITH (UPDLOCK, HOLDLOCK)
        WHERE [연동키] = @운영기준_연동키 AND [종류] = @운영기준_종류 AND [시작일] = @운영기준_시작일;
        IF @운영기준ID IS NULL
        BEGIN
            IF @운영기준_신규 = 0 THROW 51021, N'기존 대상 없음', 1;
            INSERT INTO dbo.[운영기준] (
                [연동키],
                [종류],
                [시작일],
                [종료일],
                [비용한도],
                [통화],
                [인증만료시각]
            )
            VALUES (
                @운영기준_연동키,
                @운영기준_종류,
                @운영기준_시작일,
                @운영기준_종료일,
                @운영기준_비용한도,
                @운영기준_통화,
                @운영기준_인증만료시각
            );
            SET @운영기준ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [종료일],
                   [비용한도],
                   [통화],
                   [인증만료시각]
            FROM dbo.[운영기준] WHERE ID=@운영기준ID
            INTERSECT
            SELECT @운영기준_종료일,
                   @운영기준_비용한도,
                   @운영기준_통화,
                   @운영기준_인증만료시각
        )
        BEGIN
            IF @운영기준_신규 = 1 THROW 51021, N'업무 키 충돌', 1;
            UPDATE dbo.[운영기준]
            SET [종료일] = @운영기준_종료일,
                [비용한도] = @운영기준_비용한도,
                [통화] = @운영기준_통화,
                [인증만료시각] = @운영기준_인증만료시각
            WHERE ID = @운영기준ID AND EXISTS (SELECT [종료일] INTERSECT SELECT @운영기준_기대종료일);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @운영기준ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-149 · 만료시각이 있는 연동의 기준값을 반환한다. 키 원문은 포함하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P149_인증만료조회
    @실행주체 nvarchar(180),
    @운영기준_종류 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @운영기준_종류 IS NULL OR LEN(@운영기준_종류) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-149'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[연동키],
               r.[종류],
               r.[시작일],
               r.[종료일],
               r.[비용한도],
               r.[통화],
               r.[인증만료시각]
        INTO #조회범위
        FROM dbo.[운영기준] AS r
        WHERE r.[종류] = @운영기준_종류
          AND (r.인증만료시각 IS NOT NULL);
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [연동키],
               [종류],
               [시작일],
               [종료일],
               [비용한도],
               [통화],
               [인증만료시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-150 · 실제 외부 사본으로 수행한 복원 결과와 손실 구간을 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P150_복원시험기록
    @실행주체 nvarchar(180),
    @복원시험_시험키 uniqueidentifier,
    @복원시험_사본참조 nvarchar(180),
    @복원시험_대상 nvarchar(80),
    @복원시험_백업시각 datetime2(3),
    @복원시험_시작시각 datetime2(3),
    @복원시험_종료시각 datetime2(3),
    @복원시험_결과 nvarchar(80),
    @복원시험_손실시작 datetime2(3),
    @복원시험_손실종료 datetime2(3),
    @복원시험_담당자 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @복원시험ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @복원시험ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @복원시험_시험키 IS NULL
        OR @복원시험_사본참조 IS NULL OR LEN(@복원시험_사본참조) = 0
        OR @복원시험_대상 IS NULL OR LEN(@복원시험_대상) = 0
        OR @복원시험_백업시각 IS NULL
        OR @복원시험_시작시각 IS NULL
        OR @복원시험_종료시각 IS NULL
        OR @복원시험_결과 IS NULL OR LEN(@복원시험_결과) = 0
        OR @복원시험_담당자 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-150'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @복원시험ID = ID
        FROM dbo.[복원시험] WITH (UPDLOCK, HOLDLOCK)
        WHERE [시험키] = @복원시험_시험키;
        IF @복원시험ID IS NULL OR NOT EXISTS (
            SELECT [시험키],
                   [사본참조],
                   [대상],
                   [백업시각],
                   [시작시각],
                   [종료시각],
                   [결과],
                   [손실시작],
                   [손실종료],
                   [담당자]
            FROM dbo.[복원시험] WHERE ID=@복원시험ID
            INTERSECT
            SELECT @복원시험_시험키,
                   @복원시험_사본참조,
                   @복원시험_대상,
                   @복원시험_백업시각,
                   @복원시험_시작시각,
                   @복원시험_종료시각,
                   @복원시험_결과,
                   @복원시험_손실시작,
                   @복원시험_손실종료,
                   @복원시험_담당자
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @복원시험ID = NULL;




        -- 복원시험 반영
        SELECT @복원시험ID = ID
        FROM dbo.[복원시험] WITH (UPDLOCK, HOLDLOCK)
        WHERE [시험키] = @복원시험_시험키;
        IF @복원시험ID IS NULL
        BEGIN
            INSERT INTO dbo.[복원시험] (
                [시험키],
                [사본참조],
                [대상],
                [백업시각],
                [시작시각],
                [종료시각],
                [결과],
                [손실시작],
                [손실종료],
                [담당자]
            )
            VALUES (
                @복원시험_시험키,
                @복원시험_사본참조,
                @복원시험_대상,
                @복원시험_백업시각,
                @복원시험_시작시각,
                @복원시험_종료시각,
                @복원시험_결과,
                @복원시험_손실시작,
                @복원시험_손실종료,
                @복원시험_담당자
            );
            SET @복원시험ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [시험키],
                   [사본참조],
                   [대상],
                   [백업시각],
                   [시작시각],
                   [종료시각],
                   [결과],
                   [손실시작],
                   [손실종료],
                   [담당자]
            FROM dbo.[복원시험] WHERE ID=@복원시험ID
            INTERSECT
            SELECT @복원시험_시험키,
                   @복원시험_사본참조,
                   @복원시험_대상,
                   @복원시험_백업시각,
                   @복원시험_시작시각,
                   @복원시험_종료시각,
                   @복원시험_결과,
                   @복원시험_손실시작,
                   @복원시험_손실종료,
                   @복원시험_담당자
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @복원시험ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-151 · 자료별 근거가 없는 경우 미정으로 남긴다. 삭제를 실행하지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P151_보관근거등록
    @실행주체 nvarchar(180),
    @보관검토_자료종류 nvarchar(80),
    @보관검토_목적 nvarchar(500),
    @보관검토_검토시각 datetime2(3),
    @보관검토_검토자 bigint,
    @보관검토_근거 nvarchar(max),
    @보관검토_기한설명 nvarchar(500),
    @보관검토_결과 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @보관검토ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @보관검토ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @보관검토_자료종류 IS NULL OR LEN(@보관검토_자료종류) = 0
        OR @보관검토_목적 IS NULL OR LEN(@보관검토_목적) = 0
        OR @보관검토_검토시각 IS NULL
        OR @보관검토_검토자 IS NULL
        OR @보관검토_결과 IS NULL OR LEN(@보관검토_결과) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-151'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @보관검토ID = ID
        FROM dbo.[보관검토] WITH (UPDLOCK, HOLDLOCK)
        WHERE [자료종류] = @보관검토_자료종류 AND [검토시각] = @보관검토_검토시각 AND [검토자] = @보관검토_검토자;
        IF @보관검토ID IS NULL OR NOT EXISTS (
            SELECT [자료종류],
                   [목적],
                   [검토시각],
                   [검토자],
                   [근거],
                   [기한설명],
                   [결과]
            FROM dbo.[보관검토] WHERE ID=@보관검토ID
            INTERSECT
            SELECT @보관검토_자료종류,
                   @보관검토_목적,
                   @보관검토_검토시각,
                   @보관검토_검토자,
                   @보관검토_근거,
                   @보관검토_기한설명,
                   @보관검토_결과
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @보관검토ID = NULL;




        -- 보관검토 반영
        SELECT @보관검토ID = ID
        FROM dbo.[보관검토] WITH (UPDLOCK, HOLDLOCK)
        WHERE [자료종류] = @보관검토_자료종류 AND [검토시각] = @보관검토_검토시각 AND [검토자] = @보관검토_검토자;
        IF @보관검토ID IS NULL
        BEGIN
            INSERT INTO dbo.[보관검토] (
                [자료종류],
                [목적],
                [검토시각],
                [검토자],
                [근거],
                [기한설명],
                [결과]
            )
            VALUES (
                @보관검토_자료종류,
                @보관검토_목적,
                @보관검토_검토시각,
                @보관검토_검토자,
                @보관검토_근거,
                @보관검토_기한설명,
                @보관검토_결과
            );
            SET @보관검토ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [자료종류],
                   [목적],
                   [검토시각],
                   [검토자],
                   [근거],
                   [기한설명],
                   [결과]
            FROM dbo.[보관검토] WHERE ID=@보관검토ID
            INTERSECT
            SELECT @보관검토_자료종류,
                   @보관검토_목적,
                   @보관검토_검토시각,
                   @보관검토_검토자,
                   @보관검토_근거,
                   @보관검토_기한설명,
                   @보관검토_결과
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @보관검토ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-152 · 이전·이후 판본과 사유를 조회한다
CREATE OR ALTER PROCEDURE dbo.GL_P152_변경감사조회
    @실행주체 nvarchar(180),
    @변경감사_대상종류 nvarchar(80),
    @변경감사_대상참조 nvarchar(180),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @변경감사_대상종류 IS NULL OR LEN(@변경감사_대상종류) = 0
        OR @변경감사_대상참조 IS NULL OR LEN(@변경감사_대상참조) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-152'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[요청키],
               r.[대상종류],
               r.[대상참조],
               r.[이전판본],
               r.[이후판본],
               r.[처리자],
               r.[사유],
               r.[시각],
               r.[결과]
        INTO #조회범위
        FROM dbo.[변경감사] AS r
        WHERE r.[대상종류] = @변경감사_대상종류
          AND r.[대상참조] = @변경감사_대상참조;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [요청키],
               [대상종류],
               [대상참조],
               [이전판본],
               [이후판본],
               [처리자],
               [사유],
               [시각],
               [결과]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-153 · 업무상 허용 범위를 대조한 열람·전달 시도를 기록한다. 원문은 제외한다
CREATE OR ALTER PROCEDURE dbo.GL_P153_자료접근감사
    @실행주체 nvarchar(180),
    @민감자료접근_작업키 uniqueidentifier,
    @민감자료접근_처리자 bigint,
    @민감자료접근_자료종류 nvarchar(80),
    @민감자료접근_참조키 nvarchar(180),
    @민감자료접근_목적 nvarchar(500),
    @민감자료접근_전달범위 nvarchar(500),
    @민감자료접근_처리시각 datetime2(3),
    @민감자료접근_결과 nvarchar(80),
    @민감자료접근_장애 bigint,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @민감자료접근ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @민감자료접근ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @민감자료접근_작업키 IS NULL
        OR @민감자료접근_처리자 IS NULL
        OR @민감자료접근_자료종류 IS NULL OR LEN(@민감자료접근_자료종류) = 0
        OR @민감자료접근_참조키 IS NULL OR LEN(@민감자료접근_참조키) = 0
        OR @민감자료접근_목적 IS NULL OR LEN(@민감자료접근_목적) = 0
        OR @민감자료접근_처리시각 IS NULL
        OR @민감자료접근_결과 IS NULL OR LEN(@민감자료접근_결과) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-153'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @민감자료접근ID = ID
        FROM dbo.[민감자료접근] WITH (UPDLOCK, HOLDLOCK)
        WHERE [작업키] = @민감자료접근_작업키;
        IF @민감자료접근ID IS NULL OR NOT EXISTS (
            SELECT [작업키],
                   [처리자],
                   [자료종류],
                   [참조키],
                   [목적],
                   [전달범위],
                   [처리시각],
                   [결과],
                   [장애]
            FROM dbo.[민감자료접근] WHERE ID=@민감자료접근ID
            INTERSECT
            SELECT @민감자료접근_작업키,
                   @민감자료접근_처리자,
                   @민감자료접근_자료종류,
                   @민감자료접근_참조키,
                   @민감자료접근_목적,
                   @민감자료접근_전달범위,
                   @민감자료접근_처리시각,
                   @민감자료접근_결과,
                   @민감자료접근_장애
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @민감자료접근ID = NULL;




        -- 민감자료접근 반영
        SELECT @민감자료접근ID = ID
        FROM dbo.[민감자료접근] WITH (UPDLOCK, HOLDLOCK)
        WHERE [작업키] = @민감자료접근_작업키;
        IF @민감자료접근ID IS NULL
        BEGIN
            INSERT INTO dbo.[민감자료접근] (
                [작업키],
                [처리자],
                [자료종류],
                [참조키],
                [목적],
                [전달범위],
                [처리시각],
                [결과],
                [장애]
            )
            VALUES (
                @민감자료접근_작업키,
                @민감자료접근_처리자,
                @민감자료접근_자료종류,
                @민감자료접근_참조키,
                @민감자료접근_목적,
                @민감자료접근_전달범위,
                @민감자료접근_처리시각,
                @민감자료접근_결과,
                @민감자료접근_장애
            );
            SET @민감자료접근ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [작업키],
                   [처리자],
                   [자료종류],
                   [참조키],
                   [목적],
                   [전달범위],
                   [처리시각],
                   [결과],
                   [장애]
            FROM dbo.[민감자료접근] WHERE ID=@민감자료접근ID
            INTERSECT
            SELECT @민감자료접근_작업키,
                   @민감자료접근_처리자,
                   @민감자료접근_자료종류,
                   @민감자료접근_참조키,
                   @민감자료접근_목적,
                   @민감자료접근_전달범위,
                   @민감자료접근_처리시각,
                   @민감자료접근_결과,
                   @민감자료접근_장애
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @민감자료접근ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-154 · 모듈과 연결별 처리 지연·용량 표본을 시각별로 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P154_서비스관측등록
    @실행주체 nvarchar(180),
    @서비스관측_모듈 nvarchar(80),
    @서비스관측_장비키 nvarchar(80),
    @서비스관측_연결키 nvarchar(180),
    @서비스관측_관측시각 datetime2(3),
    @서비스관측_수준 nvarchar(80),
    @서비스관측_처리밀리초 int,
    @서비스관측_잔여바이트 bigint,
    @서비스관측_상태 nvarchar(80),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @서비스관측ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @서비스관측ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @서비스관측_모듈 IS NULL OR LEN(@서비스관측_모듈) = 0
        OR @서비스관측_장비키 IS NULL OR LEN(@서비스관측_장비키) = 0
        OR @서비스관측_연결키 IS NULL OR LEN(@서비스관측_연결키) = 0
        OR @서비스관측_관측시각 IS NULL
        OR @서비스관측_수준 IS NULL OR LEN(@서비스관측_수준) = 0
        OR @서비스관측_상태 IS NULL OR LEN(@서비스관측_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-154'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @서비스관측ID = ID
        FROM dbo.[서비스관측] WITH (UPDLOCK, HOLDLOCK)
       
                WHERE [장비키] = @서비스관측_장비키
                AND [모듈] = @서비스관측_모듈
                AND [연결키] = @서비스관측_연결키
                AND [관측시각] = @서비스관측_관측시각;
        IF @서비스관측ID IS NULL OR NOT EXISTS (
            SELECT [모듈],
                   [장비키],
                   [연결키],
                   [관측시각],
                   [수준],
                   [처리밀리초],
                   [잔여바이트],
                   [상태]
            FROM dbo.[서비스관측] WHERE ID=@서비스관측ID
            INTERSECT
            SELECT @서비스관측_모듈,
                   @서비스관측_장비키,
                   @서비스관측_연결키,
                   @서비스관측_관측시각,
                   @서비스관측_수준,
                   @서비스관측_처리밀리초,
                   @서비스관측_잔여바이트,
                   @서비스관측_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @서비스관측ID = NULL;




        -- 서비스관측 반영
        SELECT @서비스관측ID = ID
        FROM dbo.[서비스관측] WITH (UPDLOCK, HOLDLOCK)
       
                WHERE [장비키] = @서비스관측_장비키
                AND [모듈] = @서비스관측_모듈
                AND [연결키] = @서비스관측_연결키
                AND [관측시각] = @서비스관측_관측시각;
        IF @서비스관측ID IS NULL
        BEGIN
            INSERT INTO dbo.[서비스관측] (
                [모듈],
                [장비키],
                [연결키],
                [관측시각],
                [수준],
                [처리밀리초],
                [잔여바이트],
                [상태]
            )
            VALUES (
                @서비스관측_모듈,
                @서비스관측_장비키,
                @서비스관측_연결키,
                @서비스관측_관측시각,
                @서비스관측_수준,
                @서비스관측_처리밀리초,
                @서비스관측_잔여바이트,
                @서비스관측_상태
            );
            SET @서비스관측ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [모듈],
                   [장비키],
                   [연결키],
                   [관측시각],
                   [수준],
                   [처리밀리초],
                   [잔여바이트],
                   [상태]
            FROM dbo.[서비스관측] WHERE ID=@서비스관측ID
            INTERSECT
            SELECT @서비스관측_모듈,
                   @서비스관측_장비키,
                   @서비스관측_연결키,
                   @서비스관측_관측시각,
                   @서비스관측_수준,
                   @서비스관측_처리밀리초,
                   @서비스관측_잔여바이트,
                   @서비스관측_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @서비스관측ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-155 · 연결별 장애 구간과 지연을 비교한다
CREATE OR ALTER PROCEDURE dbo.GL_P155_서비스상태조회
    @실행주체 nvarchar(180),
    @서비스관측_모듈 nvarchar(80),
    @서비스관측_장비키 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @서비스관측_모듈 IS NULL OR LEN(@서비스관측_모듈) = 0
        OR @서비스관측_장비키 IS NULL OR LEN(@서비스관측_장비키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-155'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[모듈],
               r.[장비키],
               r.[연결키],
               r.[관측시각],
               r.[수준],
               r.[처리밀리초],
               r.[잔여바이트],
               r.[상태]
        INTO #조회범위
        FROM dbo.[서비스관측] AS r
        WHERE r.[모듈] = @서비스관측_모듈
          AND r.[장비키] = @서비스관측_장비키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [모듈],
               [장비키],
               [연결키],
               [관측시각],
               [수준],
               [처리밀리초],
               [잔여바이트],
               [상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-156 · 지표 산식과 원천 대조 후 기간별 분자와 분모를 저장한다. 누락은 누락 상태로 남긴다
CREATE OR ALTER PROCEDURE dbo.GL_P156_집계근거고정
    @실행주체 nvarchar(180),
    @실적집계_지표 bigint,
    @실적집계_대상키 nvarchar(80),
    @실적집계_시작일 date,
    @실적집계_종료일 date,
    @실적집계_집계시각 datetime2(3),
    @실적집계_분자 decimal(28,10),
    @실적집계_분모 decimal(28,10),
    @실적집계_원천참조 nvarchar(180),
    @실적집계_상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @실적집계ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @실적집계ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @실적집계_지표 IS NULL
        OR @실적집계_대상키 IS NULL OR LEN(@실적집계_대상키) = 0
        OR @실적집계_시작일 IS NULL
        OR @실적집계_종료일 IS NULL
        OR @실적집계_집계시각 IS NULL
        OR @실적집계_원천참조 IS NULL OR LEN(@실적집계_원천참조) = 0
        OR @실적집계_상태 IS NULL OR LEN(@실적집계_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-156'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @실적집계ID = ID
        FROM dbo.[실적집계] WITH (UPDLOCK, HOLDLOCK)
       
                WHERE [지표] = @실적집계_지표
                AND [대상키] = @실적집계_대상키
                AND [시작일] = @실적집계_시작일
                AND [종료일] = @실적집계_종료일
                AND [집계시각] = @실적집계_집계시각;
        IF @실적집계ID IS NULL OR NOT EXISTS (
            SELECT [지표],
                   [대상키],
                   [시작일],
                   [종료일],
                   [집계시각],
                   [분자],
                   [분모],
                   [원천참조],
                   [상태]
            FROM dbo.[실적집계] WHERE ID=@실적집계ID
            INTERSECT
            SELECT @실적집계_지표,
                   @실적집계_대상키,
                   @실적집계_시작일,
                   @실적집계_종료일,
                   @실적집계_집계시각,
                   @실적집계_분자,
                   @실적집계_분모,
                   @실적집계_원천참조,
                   @실적집계_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @실적집계ID = NULL;




        IF CASE WHEN (@실적집계_상태<>N'계산' OR @실적집계_분모 IS NULL OR @실적집계_분모<>0) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 실적집계 반영
        SELECT @실적집계ID = ID
        FROM dbo.[실적집계] WITH (UPDLOCK, HOLDLOCK)
       
                WHERE [지표] = @실적집계_지표
                AND [대상키] = @실적집계_대상키
                AND [시작일] = @실적집계_시작일
                AND [종료일] = @실적집계_종료일
                AND [집계시각] = @실적집계_집계시각;
        IF @실적집계ID IS NULL
        BEGIN
            INSERT INTO dbo.[실적집계] (
                [지표],
                [대상키],
                [시작일],
                [종료일],
                [집계시각],
                [분자],
                [분모],
                [원천참조],
                [상태]
            )
            VALUES (
                @실적집계_지표,
                @실적집계_대상키,
                @실적집계_시작일,
                @실적집계_종료일,
                @실적집계_집계시각,
                @실적집계_분자,
                @실적집계_분모,
                @실적집계_원천참조,
                @실적집계_상태
            );
            SET @실적집계ID = CONVERT(bigint,SCOPE_IDENTITY());
            SET @변경 = 1;
        END
        ELSE IF NOT EXISTS (
            SELECT [지표],
                   [대상키],
                   [시작일],
                   [종료일],
                   [집계시각],
                   [분자],
                   [분모],
                   [원천참조],
                   [상태]
            FROM dbo.[실적집계] WHERE ID=@실적집계ID
            INTERSECT
            SELECT @실적집계_지표,
                   @실적집계_대상키,
                   @실적집계_시작일,
                   @실적집계_종료일,
                   @실적집계_집계시각,
                   @실적집계_분자,
                   @실적집계_분모,
                   @실적집계_원천참조,
                   @실적집계_상태
        )
        BEGIN
            THROW 51021, N'같은 키에 다른 내용이 있습니다.', 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @실적집계ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-157 · 같은 지표와 대상의 기간별 집계시각과 계산 근거를 반환한다. 분모 0은 계산 불가다
CREATE OR ALTER PROCEDURE dbo.GL_P157_주간실적조회
    @실행주체 nvarchar(180),
    @실적집계_지표 bigint,
    @실적집계_대상키 nvarchar(80),
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @실적집계_지표 IS NULL
        OR @실적집계_대상키 IS NULL OR LEN(@실적집계_대상키) = 0
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-157'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[지표],
               r.[대상키],
               r.[시작일],
               r.[종료일],
               r.[집계시각],
               r.[분자],
               r.[분모],
               r.[원천참조],
               r.[상태]
        INTO #조회범위
        FROM dbo.[실적집계] AS r
        WHERE r.[지표] = @실적집계_지표
          AND r.[대상키] = @실적집계_대상키
          AND r.[집계시각] >= @시작
          AND r.[집계시각] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [지표],
               [대상키],
               [시작일],
               [종료일],
               [집계시각],
               [분자],
               [분모],
               [원천참조],
               [상태]
        FROM #조회범위
        ORDER BY 집계시각 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-158 · 지정 출처의 사용 여부와 연결 참조를 반환한다. 인증정보 원문은 제외한다
CREATE OR ALTER PROCEDURE dbo.GL_P158_출처연결조회
    @실행주체 nvarchar(180),
    @출처_출처코드 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @출처_출처코드 IS NULL OR LEN(@출처_출처코드) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-158'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[출처코드],
               r.[서비스명],
               r.[주소],
               r.[사용여부]
        INTO #조회범위
        FROM dbo.[출처] AS r
        WHERE r.[출처코드] = @출처_출처코드;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [출처코드],
               [서비스명],
               [주소],
               [사용여부]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-159 · 현재 작업의 허용 여부와 만료시각을 대조한다
CREATE OR ALTER PROCEDURE dbo.GL_P159_이용근거조회
    @실행주체 nvarchar(180),
    @이용근거_출처 bigint,
    @이용근거_작업종류 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @이용근거_출처 IS NULL
        OR @이용근거_작업종류 IS NULL OR LEN(@이용근거_작업종류) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-159'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[출처],
               r.[작업종류],
               r.[근거위치],
               r.[허용여부],
               r.[확인자],
               r.[확인시각],
               r.[만료시각]
        INTO #조회범위
        FROM dbo.[이용근거] AS r
        WHERE r.[출처] = @이용근거_출처
          AND r.[작업종류] = @이용근거_작업종류;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [출처],
               [작업종류],
               [근거위치],
               [허용여부],
               [확인자],
               [확인시각],
               [만료시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-160 · 반영 여부 미확인 시 수신자별 결과를 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P160_수신기록조회
    @실행주체 nvarchar(180),
    @통지수신_통지 bigint,
    @통지수신_수신자키 nvarchar(180),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @통지수신_통지 IS NULL
        OR @통지수신_수신자키 IS NULL OR LEN(@통지수신_수신자키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-160'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[통지],
               r.[수신자키],
               r.[결과],
               r.[처리시각]
        INTO #조회범위
        FROM dbo.[통지수신] AS r
        WHERE r.[통지] = @통지수신_통지
          AND r.[수신자키] = @통지수신_수신자키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [통지],
               [수신자키],
               [결과],
               [처리시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-161 · 허용된 원문에 대응한 검증 결과를 조회한다
CREATE OR ALTER PROCEDURE dbo.GL_P161_판정근거조회
    @실행주체 nvarchar(180),
    @판정요청_요청키 uniqueidentifier,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @판정요청_요청키 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-161'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[요청키],
               r.[판본],
               r.[채팅],
               r.[목적],
               r.[요청시각],
               r.[응답시각],
               r.[판정내용],
               r.[검증상태],
               r.[비용],
               r.[통화],
               r.[사용량],
               r.[사용단위]
        INTO #조회범위
        FROM dbo.[판정요청] AS r
        WHERE r.[요청키] = @판정요청_요청키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [요청키],
               [판본],
               [채팅],
               [목적],
               [요청시각],
               [응답시각],
               [판정내용],
               [검증상태],
               [비용],
               [통화],
               [사용량],
               [사용단위]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-162 · 최대 순번 심사 한 건만 반환한다. 미심사는 승인으로 보지 않는다
CREATE OR ALTER PROCEDURE dbo.GL_P162_최종심사조회
    @실행주체 nvarchar(180),
    @문안심사_문안 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @문안심사_문안 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-162'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT TOP (1) r.[ID],
               r.[문안],
               r.[순번],
               r.[검토자],
               r.[결정],
               r.[사유],
               r.[결정시각]
        INTO #조회범위
        FROM dbo.[문안심사] AS r
        WHERE r.[문안] = @문안심사_문안
        ORDER BY 순번 DESC, ID ASC;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [문안],
               [순번],
               [검토자],
               [결정],
               [사유],
               [결정시각]
        FROM #조회범위
        ORDER BY 순번 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-163 · 시도번호와 관측번호 순으로 전송 결과를 대조한다
CREATE OR ALTER PROCEDURE dbo.GL_P163_전송시도조회
    @실행주체 nvarchar(180),
    @전송시도_전송 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @전송시도_전송 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-163'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[전송],
               r.[시도번호],
               r.[관측번호],
               r.[관측시각],
               r.[결과],
               r.[외부결과키],
               r.[사유]
        INTO #조회범위
        FROM dbo.[전송시도] AS r
        WHERE r.[전송] = @전송시도_전송;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [전송],
               [시도번호],
               [관측번호],
               [관측시각],
               [결과],
               [외부결과키],
               [사유]
        FROM #조회범위
        ORDER BY 시도번호 DESC, 관측번호 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-164 · 이름 검색만으로 동일인을 확정하지 않는다. 검증된 원천 회원키로만 연결한다
CREATE OR ALTER PROCEDURE dbo.GL_P164_고객이력식별
    @실행주체 nvarchar(180),
    @고객_출처 bigint,
    @고객_회원키 nvarchar(180),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @고객_출처 IS NULL
        OR @고객_회원키 IS NULL OR LEN(@고객_회원키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-164'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[출처],
               r.[회원키],
               r.[표시명],
               r.[연락참조],
               r.[가입원문],
               r.[가입상태]
        INTO #조회범위
        FROM dbo.[고객] AS r
        WHERE r.[출처] = @고객_출처
          AND r.[회원키] = @고객_회원키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [출처],
               [회원키],
               [표시명],
               [연락참조],
               [가입원문],
               [가입상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-165 · 적용 조건과 현재 계약 판본을 대조한다
CREATE OR ALTER PROCEDURE dbo.GL_P165_계약조건조회
    @실행주체 nvarchar(180),
    @제휴계약_제휴사키 nvarchar(80),
    @제휴계약_계약키 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @제휴계약_제휴사키 IS NULL OR LEN(@제휴계약_제휴사키) = 0
        OR @제휴계약_계약키 IS NULL OR LEN(@제휴계약_계약키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-165'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[제휴사키],
               r.[계약키],
               r.[판번호],
               r.[제휴사명],
               r.[연락참조],
               r.[시작일],
               r.[종료일],
               r.[조건]
        INTO #조회범위
        FROM dbo.[제휴계약] AS r
        WHERE r.[제휴사키] = @제휴계약_제휴사키
          AND r.[계약키] = @제휴계약_계약키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [제휴사키],
               [계약키],
               [판번호],
               [제휴사명],
               [연락참조],
               [시작일],
               [종료일],
               [조건]
        FROM #조회범위
        ORDER BY 판번호 DESC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-166 · 지정 채널의 권한 확인 시점과 활성 여부만 운영 범위에서 제공한다
CREATE OR ALTER PROCEDURE dbo.GL_P166_채널확인조회
    @실행주체 nvarchar(180),
    @채널_외부키 nvarchar(180),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @채널_외부키 IS NULL OR LEN(@채널_외부키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-166'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[외부키],
               r.[채널명],
               r.[권한확인시각],
               r.[활성여부]
        INTO #조회범위
        FROM dbo.[채널] AS r
        WHERE r.[외부키] = @채널_외부키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [외부키],
               [채널명],
               [권한확인시각],
               [활성여부]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-167 · 이미 처리한 입장·후원 여부를 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P167_인사처리조회
    @실행주체 nvarchar(180),
    @채팅조치_방송 bigint,
    @채팅조치_조치종류 nvarchar(80),
    @채팅조치_대상키 nvarchar(180),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @채팅조치_방송 IS NULL
        OR @채팅조치_조치종류 IS NULL OR LEN(@채팅조치_조치종류) = 0
        OR @채팅조치_대상키 IS NULL OR LEN(@채팅조치_대상키) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-167'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[방송],
               r.[사건],
               r.[조치종류],
               r.[대상키],
               r.[전송],
               r.[상태]
        INTO #조회범위
        FROM dbo.[채팅조치] AS r
        WHERE r.[방송] = @채팅조치_방송
          AND r.[조치종류] = @채팅조치_조치종류
          AND r.[대상키] = @채팅조치_대상키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [방송],
               [사건],
               [조치종류],
               [대상키],
               [전송],
               [상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-168 · 발표 전 기존 추첨 결과를 확인해 재추첨을 방지한다
CREATE OR ALTER PROCEDURE dbo.GL_P168_추첨확인조회
    @실행주체 nvarchar(180),
    @당첨_이벤트 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @당첨_이벤트 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-168'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[이벤트],
               r.[순번],
               r.[응모],
               r.[추첨시각]
        INTO #조회범위
        FROM dbo.[당첨] AS r
        WHERE r.[이벤트] = @당첨_이벤트;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [이벤트],
               [순번],
               [응모],
               [추첨시각]
        FROM #조회범위
        ORDER BY 순번 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-169 · 수령 확인과 발송 내역을 구분한다
CREATE OR ALTER PROCEDURE dbo.GL_P169_경품이력조회
    @실행주체 nvarchar(180),
    @경품지급_발표 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @경품지급_발표 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-169'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[발표],
               r.[품목번호],
               r.[품목명],
               r.[수령참조],
               r.[담당자],
               r.[발송시각],
               r.[수령시각],
               r.[상태]
        INTO #조회범위
        FROM dbo.[경품지급] AS r
        WHERE r.[발표] = @경품지급_발표;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [발표],
               [품목번호],
               [품목명],
               [수령참조],
               [담당자],
               [발송시각],
               [수령시각],
               [상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-170 · 승인된 직원만 노출한다. 인증참조와 로그인명은 제외한다
CREATE OR ALTER PROCEDURE dbo.GL_P170_사내연락처조회
    @실행주체 nvarchar(180),
    @직원_상태 nvarchar(24),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @직원_상태 IS NULL OR LEN(@직원_상태) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-170'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[로그인명],
               r.[성명],
               r.[연락처참조],
               r.[담당업무],
               r.[상태],
               r.[등록시각]
        INTO #조회범위
        FROM dbo.[직원] AS r
        WHERE r.[상태] = @직원_상태
          AND (r.상태=N'승인');
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [로그인명],
               [성명],
               [연락처참조],
               [담당업무],
               [상태],
               [등록시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-171 · 미배정 상태이며 담당자가 없는 건만 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P171_미배정업무조회
    @실행주체 nvarchar(180),
    @업무요청_상태 nvarchar(24),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @업무요청_상태 IS NULL OR LEN(@업무요청_상태) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-171'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[요청키],
               r.[요청자],
               r.[담당자],
               r.[제목],
               r.[내용],
               r.[기한],
               r.[상태]
        INTO #조회범위
        FROM dbo.[업무요청] AS r
        WHERE r.[상태] = @업무요청_상태
          AND (r.담당자 IS NULL AND r.상태=N'미배정');
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [요청키],
               [요청자],
               [담당자],
               [제목],
               [내용],
               [기한],
               [상태]
        FROM #조회범위
        ORDER BY 기한 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-172 · 업무에 남긴 경과·보류·결정 근거를 순서대로 표시한다
CREATE OR ALTER PROCEDURE dbo.GL_P172_업무근거조회
    @실행주체 nvarchar(180),
    @업무기록_업무 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @업무기록_업무 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-172'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[업무],
               r.[순번],
               r.[작성자],
               r.[구분],
               r.[내용],
               r.[기록시각]
        INTO #조회범위
        FROM dbo.[업무기록] AS r
        WHERE r.[업무] = @업무기록_업무;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [업무],
               [순번],
               [작성자],
               [구분],
               [내용],
               [기록시각]
        FROM #조회범위
        ORDER BY 순번 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-173 · 방송 준비 자료와 완료 상태를 순번별로 표시한다
CREATE OR ALTER PROCEDURE dbo.GL_P173_진행표조회
    @실행주체 nvarchar(180),
    @진행항목_일정 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @진행항목_일정 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-173'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[일정],
               r.[구분],
               r.[순번],
               r.[내용],
               r.[자료],
               r.[완료여부]
        INTO #조회범위
        FROM dbo.[진행항목] AS r
        WHERE r.[일정] = @진행항목_일정;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [일정],
               [구분],
               [순번],
               [내용],
               [자료],
               [완료여부]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-174 · 지정한 검수본의 시점별 의견을 조회한다
CREATE OR ALTER PROCEDURE dbo.GL_P174_수정목록조회
    @실행주체 nvarchar(180),
    @수정의견_검수 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @수정의견_검수 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-174'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[검수],
               r.[순번],
               r.[위치밀리초],
               r.[의견],
               r.[반영본]
        INTO #조회범위
        FROM dbo.[수정의견] AS r
        WHERE r.[검수] = @수정의견_검수;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [검수],
               [순번],
               [위치밀리초],
               [의견],
               [반영본]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-175 · 채널의 실제 게시 주소와 시각을 대조한다
CREATE OR ALTER PROCEDURE dbo.GL_P175_게시결과조회
    @실행주체 nvarchar(180),
    @영상게시_채널 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @영상게시_채널 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-175'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[검수],
               r.[채널],
               r.[게시키],
               r.[주소],
               r.[발행시각]
        INTO #조회범위
        FROM dbo.[영상게시] AS r
        WHERE r.[채널] = @영상게시_채널;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [검수],
               [채널],
               [게시키],
               [주소],
               [발행시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-176 · 해당 심사의 실제 지급 내역을 조회한다
CREATE OR ALTER PROCEDURE dbo.GL_P176_지급내역확인
    @실행주체 nvarchar(180),
    @지급내역_심사 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @지급내역_심사 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-176'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[심사],
               r.[지급키],
               r.[지급시각],
               r.[금액],
               r.[통화],
               r.[확인자]
        INTO #조회범위
        FROM dbo.[지급내역] AS r
        WHERE r.[심사] = @지급내역_심사;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [심사],
               [지급키],
               [지급시각],
               [금액],
               [통화],
               [확인자]
        FROM #조회범위
        ORDER BY 지급시각 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-177 · 기간 내 매출·환불·입금을 별개로 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P177_제휴원장조회
    @실행주체 nvarchar(180),
    @제휴거래_계약 bigint,
    @제휴거래_통화 nvarchar(80),
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @제휴거래_계약 IS NULL
        OR @제휴거래_통화 IS NULL OR LEN(@제휴거래_통화) = 0
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-177'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[계약],
               r.[거래키],
               r.[구분],
               r.[금액],
               r.[통화],
               r.[발생시각],
               r.[원거래]
        INTO #조회범위
        FROM dbo.[제휴거래] AS r
        WHERE r.[계약] = @제휴거래_계약
          AND r.[통화] = @제휴거래_통화
          AND r.[발생시각] >= @시작
          AND r.[발생시각] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [계약],
               [거래키],
               [구분],
               [금액],
               [통화],
               [발생시각],
               [원거래]
        FROM #조회범위
        ORDER BY 발생시각 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-178 · 자산번호로 사용 가능한 장비를 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P178_장비검색
    @실행주체 nvarchar(180),
    @장비_자산번호 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @장비_자산번호 IS NULL OR LEN(@장비_자산번호) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-178'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[자산번호],
               r.[장비명],
               r.[사용여부]
        INTO #조회범위
        FROM dbo.[장비] AS r
        WHERE r.[자산번호] = @장비_자산번호;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [자산번호],
               [장비명],
               [사용여부]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-179 · 본인의 신청과 승인 여부를 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P179_휴가신청조회
    @실행주체 nvarchar(180),
    @휴가_직원 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @휴가_직원 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-179'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[신청키],
               r.[직원],
               r.[시작일],
               r.[종료일],
               r.[대체자],
               r.[승인자],
               r.[상태],
               r.[결정시각]
        INTO #조회범위
        FROM dbo.[휴가] AS r
        WHERE r.[직원] = @휴가_직원;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [신청키],
               [직원],
               [시작일],
               [종료일],
               [대체자],
               [승인자],
               [상태],
               [결정시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-180 · 완료시각이 없는 항목만 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P180_입퇴사미완료조회
    @실행주체 nvarchar(180),
    @인사점검_직원 bigint,
    @인사점검_회차키 uniqueidentifier,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @인사점검_직원 IS NULL
        OR @인사점검_회차키 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-180'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[직원],
               r.[회차키],
               r.[구분],
               r.[항목],
               r.[담당자],
               r.[완료시각],
               r.[근거참조]
        INTO #조회범위
        FROM dbo.[인사점검] AS r
        WHERE r.[직원] = @인사점검_직원
          AND r.[회차키] = @인사점검_회차키
          AND (r.완료시각 IS NULL);
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [직원],
               [회차키],
               [구분],
               [항목],
               [담당자],
               [완료시각],
               [근거참조]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-181 · 자정을 넘긴 근무를 실제 시각으로 반환한다
CREATE OR ALTER PROCEDURE dbo.GL_P181_근무이력조회
    @실행주체 nvarchar(180),
    @근무기록_직원 bigint,
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @근무기록_직원 IS NULL
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-181'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[직원],
               r.[방송],
               r.[시작시각],
               r.[종료시각]
        INTO #조회범위
        FROM dbo.[근무기록] AS r
        WHERE r.[직원] = @근무기록_직원
          AND r.[시작시각] >= @시작
          AND r.[시작시각] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [직원],
               [방송],
               [시작시각],
               [종료시각]
        FROM #조회범위
        ORDER BY 시작시각 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-182 · 본인 평가에 대한 신청과 처리 내역만 표시한다
CREATE OR ALTER PROCEDURE dbo.GL_P182_이의처리조회
    @실행주체 nvarchar(180),
    @평가이의_평가 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @평가이의_평가 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-182'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[평가],
               r.[순번],
               r.[신청시각],
               r.[신청내용],
               r.[처리자],
               r.[처리결과],
               r.[처리시각]
        INTO #조회범위
        FROM dbo.[평가이의] AS r
        WHERE r.[평가] = @평가이의_평가
          AND (EXISTS (SELECT 1 FROM dbo.개인평가 z WHERE z.ID=r.평가 AND z.직원=@본인));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [평가],
               [순번],
               [신청시각],
               [신청내용],
               [처리자],
               [처리결과],
               [처리시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-183 · 해당 분기에 배정된 예산과 통화를 제공한다
CREATE OR ALTER PROCEDURE dbo.GL_P183_배정예산조회
    @실행주체 nvarchar(180),
    @제작예산_연도 int,
    @제작예산_분기 int,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @제작예산_연도 IS NULL
        OR @제작예산_분기 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-183'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[연도],
               r.[분기],
               r.[항목],
               r.[진행자],
               r.[배정액],
               r.[통화]
        INTO #조회범위
        FROM dbo.[제작예산] AS r
        WHERE r.[연도] = @제작예산_연도
          AND r.[분기] = @제작예산_분기;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [연도],
               [분기],
               [항목],
               [진행자],
               [배정액],
               [통화]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-184 · 복구 전후 시점별 누락 건수와 조치 기록을 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P184_장애경과조회
    @실행주체 nvarchar(180),
    @장애조치_장애 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @장애조치_장애 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-184'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[장애],
               r.[순번],
               r.[처리자],
               r.[시각],
               r.[내용],
               r.[누락건수],
               r.[응답밀리초],
               r.[초당처리량],
               r.[대기밀리초]
        INTO #조회범위
        FROM dbo.[장애조치] AS r
        WHERE r.[장애] = @장애조치_장애;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [장애],
               [순번],
               [처리자],
               [시각],
               [내용],
               [누락건수],
               [응답밀리초],
               [초당처리량],
               [대기밀리초]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-185 · 시험 대상과 소요 시간의 원천 일시를 제공한다
CREATE OR ALTER PROCEDURE dbo.GL_P185_복원증거조회
    @실행주체 nvarchar(180),
    @복원시험_시험키 uniqueidentifier,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @복원시험_시험키 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-185'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[시험키],
               r.[사본참조],
               r.[대상],
               r.[백업시각],
               r.[시작시각],
               r.[종료시각],
               r.[결과],
               r.[손실시작],
               r.[손실종료],
               r.[담당자]
        INTO #조회범위
        FROM dbo.[복원시험] AS r
        WHERE r.[시험키] = @복원시험_시험키;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [시험키],
               [사본참조],
               [대상],
               [백업시각],
               [시작시각],
               [종료시각],
               [결과],
               [손실시작],
               [손실종료],
               [담당자]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-186 · 같은 자료의 과거 판단과 최신 미결 여부를 구분한다
CREATE OR ALTER PROCEDURE dbo.GL_P186_보관근거조회
    @실행주체 nvarchar(180),
    @보관검토_자료종류 nvarchar(80),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @보관검토_자료종류 IS NULL OR LEN(@보관검토_자료종류) = 0
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-186'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[자료종류],
               r.[목적],
               r.[검토시각],
               r.[검토자],
               r.[근거],
               r.[기한설명],
               r.[결과]
        INTO #조회범위
        FROM dbo.[보관검토] AS r
        WHERE r.[자료종류] = @보관검토_자료종류;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [자료종류],
               [목적],
               [검토시각],
               [검토자],
               [근거],
               [기한설명],
               [결과]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-187 · 해당 기간의 체험 신청별로 결제 상태가 결제인 근거가 하나 이상인 건만 반환한다. 중복 결제는 한 번만 센다
CREATE OR ALTER PROCEDURE dbo.GL_P187_체험전환근거조회
    @실행주체 nvarchar(180),
    @체험신청_상태 nvarchar(24),
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @체험신청_상태 IS NULL OR LEN(@체험신청_상태) = 0
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-187'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[원문],
               r.[고객],
               r.[신청시각],
               r.[연락참조],
               r.[다음연락시각],
               r.[상태]
        INTO #조회범위
        FROM dbo.[체험신청] AS r
        WHERE r.[상태] = @체험신청_상태
          AND r.[신청시각] >= @시작
          AND r.[신청시각] < @끝
          AND (EXISTS (SELECT 1 FROM dbo.체험결제 z WHERE z.체험=r.ID AND z.상태=N'결제'));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [원문],
               [고객],
               [신청시각],
               [연락참조],
               [다음연락시각],
               [상태]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-188 · 기간 내 호출별 비용을 같은 통화로 조회하고 금액 미확인은 누락으로 구분한다
CREATE OR ALTER PROCEDURE dbo.GL_P188_인공지능비용조회
    @실행주체 nvarchar(180),
    @판정요청_통화 nvarchar(80),
    @시작 datetime2(3),
    @끝 datetime2(3),
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @판정요청_통화 IS NULL OR LEN(@판정요청_통화) = 0
        OR @시작 IS NULL
        OR @끝 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
        OR @시작 >= @끝
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-188'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[요청키],
               r.[판본],
               r.[채팅],
               r.[목적],
               r.[요청시각],
               r.[응답시각],
               r.[판정내용],
               r.[검증상태],
               r.[비용],
               r.[통화],
               r.[사용량],
               r.[사용단위]
        INTO #조회범위
        FROM dbo.[판정요청] AS r
        WHERE r.[통화] = @판정요청_통화
          AND r.[요청시각] >= @시작
          AND r.[요청시각] < @끝;
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [요청키],
               [판본],
               [채팅],
               [목적],
               [요청시각],
               [응답시각],
               [판정내용],
               [검증상태],
               [비용],
               [통화],
               [사용량],
               [사용단위]
        FROM #조회범위
        ORDER BY 요청시각 ASC, ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-189 · 검증 대상 본인 요청의 사용·회수·만료만 조회한다
CREATE OR ALTER PROCEDURE dbo.GL_P189_인증상태조회
    @실행주체 nvarchar(180),
    @인증요청_요청키 uniqueidentifier,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @인증요청_요청키 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-189'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[요청키],
               r.[목적],
               r.[대상참조],
               r.[직원],
               r.[만료시각],
               r.[사용시각],
               r.[회수시각],
               r.[실패횟수]
        INTO #조회범위
        FROM dbo.[인증요청] AS r
        WHERE r.[요청키] = @인증요청_요청키
          AND ((r.직원=@본인 OR r.대상참조=@실행주체));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [요청키],
               [목적],
               [대상참조],
               [직원],
               [만료시각],
               [사용시각],
               [회수시각],
               [실패횟수]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-190 · 종료되지 않은 미만료 세션과 현재 승인 계정만 허용한다
CREATE OR ALTER PROCEDURE dbo.GL_P190_세션검증조회
    @실행주체 nvarchar(180),
    @세션_세션참조 uniqueidentifier,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @세션_세션참조 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-190'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[직원],
               r.[시작시각],
               r.[만료시각],
               r.[종료시각],
               r.[추가인증시각]
        INTO #조회범위
        FROM dbo.[세션] AS r
        WHERE r.[세션참조] = @세션_세션참조
          AND (r.직원=@본인
                  AND r.종료시각 IS NULL
                  AND r.만료시각>@지금
                  AND EXISTS (SELECT 1
                  FROM dbo.직원 z
                  WHERE z.ID=r.직원
                  AND z.상태=N'승인'));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [직원],
               [시작시각],
               [만료시각],
               [종료시각],
               [추가인증시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-191 · 유효한 미사용 요청에 한해 기존 횟수보다 정확히 1 큰 값으로 변경한다
CREATE OR ALTER PROCEDURE dbo.GL_P191_인증실패누적
    @실행주체 nvarchar(180),
    @인증요청_ID bigint,
    @인증요청_실패횟수 int,
    @인증요청_기대실패횟수 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @인증요청ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @인증요청ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @인증요청_ID IS NULL
        OR @인증요청_실패횟수 IS NULL
        OR @인증요청_기대실패횟수 IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-191'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @인증요청ID = ID
        FROM dbo.[인증요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @인증요청_ID;
        IF @인증요청ID IS NULL OR NOT EXISTS (
            SELECT [실패횟수]
            FROM dbo.[인증요청] WHERE ID=@인증요청ID
            INTERSECT
            SELECT @인증요청_실패횟수
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @인증요청ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.인증요청 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@인증요청_ID
                AND 사용시각 IS NULL
                AND 회수시각 IS NULL
                AND 만료시각>@지금
                AND 실패횟수+1=@인증요청_실패횟수)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 인증요청 반영
        SELECT @인증요청ID = ID
        FROM dbo.[인증요청] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @인증요청_ID;
        IF @인증요청ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [실패횟수]
            FROM dbo.[인증요청] WHERE ID=@인증요청ID
            INTERSECT
            SELECT @인증요청_실패횟수
        )
        BEGIN
            UPDATE dbo.[인증요청]
            SET [실패횟수] = @인증요청_실패횟수
            WHERE ID = @인증요청ID AND EXISTS (SELECT [실패횟수] INTERSECT SELECT @인증요청_기대실패횟수);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @인증요청ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-192 · 해당 영상의 배정된 편집자만 실제 완료시각을 기록한다
CREATE OR ALTER PROCEDURE dbo.GL_P192_편집완료반영
    @실행주체 nvarchar(180),
    @영상_ID bigint,
    @영상_편집완료 datetime2(3),
    @영상_기대편집완료 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @영상ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @영상ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @영상_ID IS NULL
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-192'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @영상ID = ID
        FROM dbo.[영상] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @영상_ID;
        IF @영상ID IS NULL OR NOT EXISTS (
            SELECT [편집완료]
            FROM dbo.[영상] WHERE ID=@영상ID
            INTERSECT
            SELECT @영상_편집완료
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @영상ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.영상 v WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.업무요청 w WITH (UPDLOCK, HOLDLOCK) ON w.ID=v.업무
                WHERE v.ID=@영상_ID
                AND w.담당자=@본인
                AND v.제작시작<=@영상_편집완료)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 영상 반영
        SELECT @영상ID = ID
        FROM dbo.[영상] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @영상_ID;
        IF @영상ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [편집완료]
            FROM dbo.[영상] WHERE ID=@영상ID
            INTERSECT
            SELECT @영상_편집완료
        )
        BEGIN
            UPDATE dbo.[영상]
            SET [편집완료] = @영상_편집완료
            WHERE ID = @영상ID AND EXISTS (SELECT [편집완료] INTERSECT SELECT @영상_기대편집완료);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @영상ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-193 · 신청자 본인의 미사용 건만 취소한다. 사용 기록이 있다면 복원 절차로 넘긴다
CREATE OR ALTER PROCEDURE dbo.GL_P193_미사용휴가취소
    @실행주체 nvarchar(180),
    @휴가_ID bigint,
    @휴가_상태 nvarchar(24),
    @휴가_기대상태 nvarchar(24),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @휴가ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @휴가ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @휴가_ID IS NULL
        OR @휴가_상태 IS NULL OR LEN(@휴가_상태) = 0
        OR @휴가_기대상태 IS NULL OR LEN(@휴가_기대상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-193'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @휴가ID = ID
        FROM dbo.[휴가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @휴가_ID;
        IF @휴가ID IS NULL OR NOT EXISTS (
            SELECT [상태]
            FROM dbo.[휴가] WHERE ID=@휴가ID
            INTERSECT
            SELECT @휴가_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @휴가ID = NULL;




        IF CASE WHEN (@휴가_상태=N'취소'
                AND EXISTS(SELECT 1
                FROM dbo.휴가 WITH (UPDLOCK, HOLDLOCK)
                WHERE ID=@휴가_ID
                AND 직원=@본인
                AND 상태 IN(N'신청',N'승인'))
                AND NOT EXISTS(SELECT 1
                FROM dbo.연차변동 WITH (UPDLOCK, HOLDLOCK)
                WHERE 휴가=@휴가_ID)) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 휴가 반영
        SELECT @휴가ID = ID
        FROM dbo.[휴가] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @휴가_ID;
        IF @휴가ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [상태]
            FROM dbo.[휴가] WHERE ID=@휴가ID
            INTERSECT
            SELECT @휴가_상태
        )
        BEGIN
            UPDATE dbo.[휴가]
            SET [상태] = @휴가_상태
            WHERE ID = @휴가ID AND EXISTS (SELECT [상태] INTERSECT SELECT @휴가_기대상태);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @휴가ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-194 · 반복 안내 성공 시 다음 일시만 갱신한다. 일회성은 완료 처리한다
CREATE OR ALTER PROCEDURE dbo.GL_P194_예약다음시각반영
    @실행주체 nvarchar(180),
    @방송예약_ID bigint,
    @방송예약_다음시각 datetime2(3),
    @방송예약_상태 nvarchar(24),
    @방송예약_기대다음시각 datetime2(3),
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @방송예약ID bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @변경 bit = 0;
    DECLARE @일치 bit = 1;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @방송예약ID = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @방송예약_ID IS NULL
        OR @방송예약_상태 IS NULL OR LEN(@방송예약_상태) = 0
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-194'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 다중 변경 범위 시작
        BEGIN TRANSACTION;




        -- 기존 처리의 키와 내용 확인
        SELECT @방송예약ID = ID
        FROM dbo.[방송예약] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @방송예약_ID;
        IF @방송예약ID IS NULL OR NOT EXISTS (
            SELECT [다음시각],
                   [상태]
            FROM dbo.[방송예약] WHERE ID=@방송예약ID
            INTERSECT
            SELECT @방송예약_다음시각,
                   @방송예약_상태
        ) SET @일치 = 0;
        IF @일치 = 1
        BEGIN
            COMMIT TRANSACTION;
            SET @결과코드 = N'ALREADY_DONE';
            RETURN;
        END;
        SET @방송예약ID = NULL;




        IF CASE WHEN (EXISTS(SELECT 1
                FROM dbo.방송예약 r WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.방송 b WITH (UPDLOCK, HOLDLOCK) ON b.ID=r.방송
                WHERE r.ID=@방송예약_ID
                AND b.상태=N'진행')) THEN 1 ELSE 0 END = 0
            THROW 51021, N'업무 조건 불일치', 1;




        -- 방송예약 반영
        SELECT @방송예약ID = ID
        FROM dbo.[방송예약] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ID] = @방송예약_ID;
        IF @방송예약ID IS NULL THROW 51021, N'대상 없음', 1;
        IF NOT EXISTS (
            SELECT [다음시각],
                   [상태]
            FROM dbo.[방송예약] WHERE ID=@방송예약ID
            INTERSECT
            SELECT @방송예약_다음시각,
                   @방송예약_상태
        )
        BEGIN
            UPDATE dbo.[방송예약]
            SET [다음시각] = @방송예약_다음시각,
                [상태] = @방송예약_상태
            WHERE ID = @방송예약ID AND EXISTS (SELECT [다음시각] INTERSECT SELECT @방송예약_기대다음시각);
            IF @@ROWCOUNT <> 1 THROW 51021, N'변경 전 값 불일치', 1;
            SET @변경 = 1;
        END;




        -- 처리 결과 확정
        COMMIT TRANSACTION;
        IF @변경 = 0 SET @결과코드 = N'ALREADY_DONE';
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @방송예약ID = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO

-- P-195 · 방송에 대해 승인된 최신 문안의 검토 근거를 확인한다
CREATE OR ALTER PROCEDURE dbo.GL_P195_송출승인조회
    @실행주체 nvarchar(180),
    @송출검토_방송 bigint,
    @페이지 int,
    @크기 int,
    @결과코드 nvarchar(20) OUTPUT,
    @결과메시지 nvarchar(200) OUTPUT,
    @총건수 bigint OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @지금 datetime2(3) = SYSUTCDATETIME();
    DECLARE @본인 bigint = TRY_CONVERT(bigint, @실행주체);
    DECLARE @건너뛸행 bigint;
    SET @결과코드 = N'OK';
    SET @결과메시지 = N'';
    SET @총건수 = NULL;




    -- 1. 호출 범위와 인수 검증
    IF @@TRANCOUNT <> 0 OR @실행주체 IS NULL OR LEN(@실행주체) = 0
        OR @송출검토_방송 IS NULL
        OR @페이지 IS NULL
        OR @크기 IS NULL
        OR @페이지 < 1 OR @크기 < 1
    BEGIN
        SET @결과코드 = N'INVALID';
        SET @결과메시지 = N'입력값 또는 상위 트랜잭션 확인';
        RETURN;
    END;
    IF ISNULL(TRY_CONVERT(nvarchar(180),SESSION_CONTEXT(N'GL.Actor')),N'') <> @실행주체
        OR ISNULL(TRY_CONVERT(nvarchar(128),SESSION_CONTEXT(N'GL.Contract')),N'') <> N'P-195'
    BEGIN
        SET @결과코드 = N'DENIED';
        SET @결과메시지 = N'검증된 호출 맥락이 필요합니다';
        RETURN;
    END;




    BEGIN TRY
        -- 2. 접근 가능한 결과 범위 산정
        SET @건너뛸행 = (CONVERT(bigint, @페이지) - 1) * @크기;




        -- 3. 총건수와 페이지에 동일한 결과 사용
        SELECT r.[ID],
               r.[방송],
               r.[지표],
               r.[기사],
               r.[심사],
               r.[검토시각]
        INTO #조회범위
        FROM dbo.[송출검토] AS r
        WHERE r.[방송] = @송출검토_방송
          AND (EXISTS (SELECT 1
                  FROM dbo.문안심사 s
                  WHERE s.ID=r.심사
                  AND s.결정=N'승인'
                  AND NOT EXISTS (SELECT 1
                  FROM dbo.문안심사 z
                  WHERE z.문안=s.문안
                  AND z.순번>s.순번)));
        SET @총건수 = ROWCOUNT_BIG();




        -- 4. 최종 결과셋
        SELECT [ID],
               [방송],
               [지표],
               [기사],
               [심사],
               [검토시각]
        FROM #조회범위
        ORDER BY ID ASC
        OFFSET @건너뛸행 ROWS FETCH NEXT @크기 ROWS ONLY;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        SET @총건수 = NULL;
        SET @결과코드 = CASE WHEN ERROR_NUMBER() IN (51021,2601,2627,547) THEN N'CONFLICT' ELSE N'INTERNAL' END;
        SET @결과메시지 = LEFT(ERROR_MESSAGE(),200);
        RETURN;
    END CATCH;




    -- 반환 블록
    RETURN;
END;
GO
