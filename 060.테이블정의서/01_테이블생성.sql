-- 그라인드라이프 · 060 DB 테이블 정의서 · SQL Server
-- 신규 설치용입니다. SSMS에서 대상 사용자 DB를 선택하고 전체 파일을 한 번 실행하세요.
-- 기존 객체를 삭제하거나 수정하지 않습니다. 이미 설치된 DB는 02 스크립트로 확인하세요.
IF DB_ID() <= 4
    THROW 51000, N'대상 사용자 데이터베이스를 먼저 선택하세요.', 1;

IF @@TRANCOUNT <> 0
    THROW 51001, N'열린 트랜잭션이 없는 별도 연결에서 실행하세요.', 1;

SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;

DECLARE @conflict nvarchar(2048);
SELECT TOP (1) @conflict = N'기존 dbo 객체와 이름이 겹칩니다. 생성 중단 - ' + o.name
FROM sys.objects AS o
JOIN (VALUES
    (N'출처'),
    (N'이용근거'),
    (N'수집배정'),
    (N'수집실행'),
    (N'수집구간'),
    (N'원문'),
    (N'원문판본'),
    (N'수집대조'),
    (N'기사선별'),
    (N'지표발표'),
    (N'거래일정'),
    (N'시세근거'),
    (N'통지대기'),
    (N'통지수신'),
    (N'판정요청'),
    (N'문안'),
    (N'문안심사'),
    (N'전송'),
    (N'전송시도'),
    (N'고객'),
    (N'가입심사'),
    (N'체험신청'),
    (N'체험결제'),
    (N'문의'),
    (N'상담경과'),
    (N'표준답변'),
    (N'상담평가'),
    (N'제휴계약'),
    (N'행사'),
    (N'채널'),
    (N'방송'),
    (N'채팅사건'),
    (N'채팅조치'),
    (N'방송예약'),
    (N'출석'),
    (N'이벤트'),
    (N'응모'),
    (N'당첨'),
    (N'당첨발표'),
    (N'경품지급'),
    (N'돌파감시'),
    (N'직원'),
    (N'인증요청'),
    (N'세션'),
    (N'접근부여'),
    (N'접근이력'),
    (N'업무요청'),
    (N'업무기록'),
    (N'자료판본'),
    (N'공지확인'),
    (N'결재요청'),
    (N'결재단계'),
    (N'일정'),
    (N'일정동기화'),
    (N'진행항목'),
    (N'영상'),
    (N'편집본'),
    (N'검수요청'),
    (N'수정의견'),
    (N'영상게시'),
    (N'쇼츠구간'),
    (N'지출'),
    (N'지출심사'),
    (N'지급내역'),
    (N'회계연계'),
    (N'제휴거래'),
    (N'정산대조'),
    (N'구독'),
    (N'장비'),
    (N'장비이동'),
    (N'휴가'),
    (N'연차변동'),
    (N'인사점검'),
    (N'근로계약'),
    (N'근무기록'),
    (N'급여대조'),
    (N'개인평가'),
    (N'평가이의'),
    (N'채널관측'),
    (N'지표정의'),
    (N'월목표'),
    (N'미달대응'),
    (N'제작예산'),
    (N'매출전망'),
    (N'장애'),
    (N'장애조치'),
    (N'운영기준'),
    (N'복원시험'),
    (N'보관검토'),
    (N'변경감사'),
    (N'민감자료접근'),
    (N'서비스관측'),
    (N'발행제어'),
    (N'송출검토'),
    (N'실적집계')
) AS expected(name) ON expected.name = o.name
WHERE o.schema_id = SCHEMA_ID(N'dbo')
ORDER BY o.name;

IF @conflict IS NOT NULL
    THROW 51002, @conflict, 1;

BEGIN TRY
    BEGIN TRANSACTION;

-- 1. 기본키, 고유 제약, 행 단위 검사
-- 1. 출처 · 수집 운영
-- 원천 서비스의 접근 범위 하나를 나타낸다. 근거 B-003, B-004의 도출표 단계 참조.
CREATE TABLE [dbo].[출처]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [출처코드] nvarchar(80) NOT NULL,
    [서비스명] nvarchar(160) NOT NULL,
    [주소] nvarchar(2048) NOT NULL,
    [인증참조] nvarchar(80) NULL,
    [사용여부] bit NOT NULL,
    CONSTRAINT [PK_출처_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_출처_1] UNIQUE NONCLUSTERED ([출처코드]),
    CONSTRAINT [CK_출처_1] CHECK (LEN([출처코드]) > 0)
);

-- 2. 이용근거 · 수집 운영
-- 출처의 작업 종류별 허용 판정 한 번을 나타낸다. 근거 B-003, B-011, B-012, B-013, B-014의 도출표 단계 참조.
CREATE TABLE [dbo].[이용근거]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [출처] bigint NOT NULL,
    [작업종류] nvarchar(80) NOT NULL,
    [근거위치] nvarchar(2048) NULL,
    [허용여부] bit NOT NULL,
    [확인자] bigint NOT NULL,
    [확인시각] datetime2(3) NOT NULL,
    [만료시각] datetime2(3) NULL,
    CONSTRAINT [PK_이용근거_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_이용근거_1] UNIQUE NONCLUSTERED ([출처], [작업종류], [확인시각]),
    CONSTRAINT [CK_이용근거_1] CHECK (LEN([작업종류]) > 0)
);

-- 3. 수집배정 · 수집 운영
-- 장비에서 실행할 출처별 수집 역할 하나를 나타낸다. 근거 B-004, B-018의 도출표 단계 참조.
CREATE TABLE [dbo].[수집배정]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [출처] bigint NOT NULL,
    [장비키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [역할] nvarchar(80) NOT NULL,
    [활성여부] bit NOT NULL,
    CONSTRAINT [PK_수집배정_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_수집배정_1] UNIQUE NONCLUSTERED ([장비키], [출처], [역할]),
    CONSTRAINT [CK_수집배정_1] CHECK (LEN([장비키]) > 0)
);

-- 4. 수집실행 · 수집 운영
-- 최초 또는 재시도한 실행 한 번을 나타낸다. 근거 B-004, B-018, B-066의 도출표 단계 참조.
CREATE TABLE [dbo].[수집실행]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [배정] bigint NOT NULL,
    [실행키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [이전실행] bigint NULL,
    [시작시각] datetime2(3) NOT NULL,
    [종료시각] datetime2(3) NULL,
    [상태] nvarchar(24) NOT NULL,
    [오류내용] nvarchar(max) NULL,
    [저장건수] int NULL,
    [통지건수] int NULL,
    CONSTRAINT [PK_수집실행_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_수집실행_1] UNIQUE NONCLUSTERED ([실행키]),
    CONSTRAINT [CK_수집실행_1] CHECK ([상태] IN (N'준비', N'실행', N'중지', N'실패', N'완료')),
    CONSTRAINT [CK_수집실행_2] CHECK ([저장건수] >= 0),
    CONSTRAINT [CK_수집실행_3] CHECK ([통지건수] >= 0),
    CONSTRAINT [CK_수집실행_4] CHECK ([종료시각] >= [시작시각])
);

-- 5. 수집구간 · 수집 운영
-- 출처와 대상 종류별로 재개할 범위 하나를 나타낸다. 근거 B-005, B-006, B-007, B-008, B-018의 도출표 단계 참조.
CREATE TABLE [dbo].[수집구간]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [출처] bigint NOT NULL,
    [대상종류] nvarchar(80) NOT NULL,
    [구간키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [시작시각] datetime2(3) NULL,
    [끝시각] datetime2(3) NULL,
    [다음위치] nvarchar(180) NULL,
    [실행] bigint NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_수집구간_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_수집구간_1] UNIQUE NONCLUSTERED ([출처], [대상종류], [구간키]),
    CONSTRAINT [CK_수집구간_1] CHECK ([상태] IN (N'대기', N'처리중', N'누락', N'완료')),
    CONSTRAINT [CK_수집구간_2] CHECK ([끝시각] >= [시작시각])
);

-- 6. 원문 · 수집 운영
-- 출처 안에서 계속 추적할 원본 객체 하나를 나타낸다. 근거 B-002, B-005, B-006, B-007, B-008, B-009, B-010, B-011, B-016의 도출표 단계 참조.
CREATE TABLE [dbo].[원문]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [출처] bigint NOT NULL,
    [자료유형] nvarchar(80) NOT NULL,
    [외부키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [상위원문] bigint NULL,
    [원본주소] nvarchar(2048) NULL,
    [상태] nvarchar(24) NOT NULL,
    [최초시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_원문_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_원문_1] UNIQUE NONCLUSTERED ([출처], [자료유형], [외부키]),
    CONSTRAINT [CK_원문_1] CHECK ([상태] IN (N'유효', N'삭제확인', N'재확인'))
);

-- 7. 원문판본 · 수집 운영
-- 원문에서 관찰한 변경 한 번을 나타낸다. 근거 B-002, B-006, B-007, B-008, B-009, B-010, B-011, B-016의 도출표 단계 참조.
CREATE TABLE [dbo].[원문판본]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [원문] bigint NOT NULL,
    [판번호] int NOT NULL,
    [관찰키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [실행] bigint NOT NULL,
    [작성시각] datetime2(3) NULL,
    [수집시각] datetime2(3) NOT NULL,
    [제목] nvarchar(500) NULL,
    [본문] nvarchar(max) NULL,
    [작성자표시] nvarchar(160) NULL,
    [댓글수] int NULL,
    [추천수] int NULL,
    [삭제여부] bit NOT NULL,
    CONSTRAINT [PK_원문판본_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_원문판본_1] UNIQUE NONCLUSTERED ([원문], [판번호]),
    CONSTRAINT [UQ_원문판본_2] UNIQUE NONCLUSTERED ([원문], [관찰키]),
    CONSTRAINT [CK_원문판본_1] CHECK ([판번호] > 0),
    CONSTRAINT [CK_원문판본_2] CHECK ([댓글수] >= 0),
    CONSTRAINT [CK_원문판본_3] CHECK ([추천수] >= 0)
);

-- 8. 수집대조 · 수집 운영
-- 실행 중 대조한 자료 또는 실패 위치 한 건을 나타낸다. 근거 B-007, B-016, B-018, B-019의 도출표 단계 참조.
CREATE TABLE [dbo].[수집대조]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [실행] bigint NOT NULL,
    [대상키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [판본] bigint NULL,
    [결과] nvarchar(24) NOT NULL,
    [사유] nvarchar(max) NULL,
    [확인시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_수집대조_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_수집대조_1] UNIQUE NONCLUSTERED ([실행], [대상키]),
    CONSTRAINT [CK_수집대조_1] CHECK ([결과] IN (N'저장', N'중복', N'누락', N'거부', N'변경없음'))
);

-- 9. 기사선별 · 수집 운영
-- 기사 판본에 적용한 키워드별 선별 판단을 나타낸다. 근거 B-011의 도출표 단계 참조.
CREATE TABLE [dbo].[기사선별]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [판본] bigint NOT NULL,
    [키워드] nvarchar(80) NOT NULL,
    [판단근거] nvarchar(max) NOT NULL,
    [판단시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_기사선별_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_기사선별_1] UNIQUE NONCLUSTERED ([판본], [키워드], [판단시각]),
    CONSTRAINT [CK_기사선별_1] CHECK (LEN([키워드]) > 0)
);

-- 10. 지표발표 · 수집 자료
-- 기관별 지표 발표 회차의 한 수정본을 나타낸다. 근거 B-012, B-037의 도출표 단계 참조.
CREATE TABLE [dbo].[지표발표]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [출처] bigint NOT NULL,
    [발표키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [판번호] int NOT NULL,
    [지표명] nvarchar(160) NOT NULL,
    [기준기간] nvarchar(80) NOT NULL,
    [예정시각] datetime2(3) NOT NULL,
    [실제발표시각] datetime2(3) NULL,
    [이전치] decimal(28,10) NULL,
    [예상치] decimal(28,10) NULL,
    [실제치] decimal(28,10) NULL,
    [단위] nvarchar(80) NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_지표발표_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_지표발표_1] UNIQUE NONCLUSTERED ([출처], [발표키], [판번호]),
    CONSTRAINT [CK_지표발표_1] CHECK ([판번호] > 0),
    CONSTRAINT [CK_지표발표_2] CHECK ([상태] IN (N'예정', N'연기', N'취소', N'발표')),
    CONSTRAINT [CK_지표발표_3] CHECK (([상태] = N'발표' AND [실제치] IS NOT NULL AND [실제발표시각] IS NOT NULL) OR ([상태] <> N'발표' AND [실제치] IS NULL AND [실제발표시각] IS NULL))
);

-- 11. 거래일정 · 수집 자료
-- 시장별 거래일에 적용한 한 판본을 나타낸다. 근거 B-013, B-040의 도출표 단계 참조.
CREATE TABLE [dbo].[거래일정]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [출처] bigint NOT NULL,
    [시장] nvarchar(80) NOT NULL,
    [거래일] date NOT NULL,
    [판번호] int NOT NULL,
    [시간대] nvarchar(80) NOT NULL,
    [장구분] nvarchar(24) NOT NULL,
    [개장시각] datetime2(3) NULL,
    [종료시각] datetime2(3) NULL,
    CONSTRAINT [PK_거래일정_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_거래일정_1] UNIQUE NONCLUSTERED ([출처], [시장], [거래일], [판번호]),
    CONSTRAINT [CK_거래일정_1] CHECK ([판번호] > 0),
    CONSTRAINT [CK_거래일정_2] CHECK ([장구분] IN (N'정규', N'휴장', N'조기종료')),
    CONSTRAINT [CK_거래일정_3] CHECK (([장구분] = N'휴장' AND [개장시각] IS NULL AND [종료시각] IS NULL) OR ([장구분] <> N'휴장' AND [개장시각] IS NOT NULL AND [종료시각] IS NOT NULL AND [종료시각] > [개장시각]))
);

-- 12. 시세근거 · 수집 자료
-- 선택 종목의 기준 갱신 또는 알림 판단에 쓴 관측값을 나타낸다. 근거 B-014, B-041의 도출표 단계 참조.
CREATE TABLE [dbo].[시세근거]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [출처] bigint NOT NULL,
    [시장] nvarchar(80) NOT NULL,
    [종목] nvarchar(80) NOT NULL,
    [관측키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [거래일] date NOT NULL,
    [전거래일] date NOT NULL,
    [현재가] decimal(28,10) NOT NULL,
    [전일고점] decimal(28,10) NOT NULL,
    [전일저점] decimal(28,10) NOT NULL,
    [가격시각] datetime2(3) NOT NULL,
    [단위] nvarchar(80) NOT NULL,
    [지연여부] bit NOT NULL,
    CONSTRAINT [PK_시세근거_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_시세근거_1] UNIQUE NONCLUSTERED ([출처], [시장], [종목], [관측키]),
    CONSTRAINT [CK_시세근거_1] CHECK ([전일고점] >= [전일저점] AND [전거래일] < [거래일])
);

-- 13. 통지대기 · 서버 연동
-- 업무 변경과 함께 발급한 논리 이벤트 하나를 나타낸다. 근거 B-017, B-018, B-020, B-025, B-034, B-035, B-042의 도출표 단계 참조.
CREATE TABLE [dbo].[통지대기]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [사건키] uniqueidentifier NOT NULL,
    [발신모듈] nvarchar(80) NOT NULL,
    [종류] nvarchar(80) NOT NULL,
    [대상참조] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [발생시각] datetime2(3) NOT NULL,
    [만료시각] datetime2(3) NULL,
    [순번] int NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_통지대기_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_통지대기_1] UNIQUE NONCLUSTERED ([사건키]),
    CONSTRAINT [CK_통지대기_1] CHECK ([순번] > 0),
    CONSTRAINT [CK_통지대기_2] CHECK ([상태] IN (N'대기', N'전달', N'만료', N'실패', N'미확인'))
);

-- 14. 통지수신 · 서버 연동
-- 수신 프로그램별 사건 처리 확정 한 번을 나타낸다. 근거 B-017, B-042의 도출표 단계 참조.
CREATE TABLE [dbo].[통지수신]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [통지] bigint NOT NULL,
    [수신자키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [결과] nvarchar(24) NOT NULL,
    [처리시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_통지수신_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_통지수신_1] UNIQUE NONCLUSTERED ([통지], [수신자키]),
    CONSTRAINT [CK_통지수신_1] CHECK ([결과] IN (N'반영', N'만료', N'거부'))
);

-- 15. 판정요청 · 서버 연동
-- 원문 또는 채팅 질문을 대상으로 한 AI 호출 한 번을 나타낸다. 근거 B-020, B-021, B-025, B-067의 도출표 단계 참조.
CREATE TABLE [dbo].[판정요청]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [요청키] uniqueidentifier NOT NULL,
    [판본] bigint NULL,
    [채팅] bigint NULL,
    [목적] nvarchar(80) NOT NULL,
    [요청시각] datetime2(3) NOT NULL,
    [응답시각] datetime2(3) NULL,
    [판정내용] nvarchar(max) NULL,
    [검증상태] nvarchar(24) NOT NULL,
    [비용] decimal(19,4) NULL,
    [통화] nvarchar(80) NULL,
    [사용량] int NULL,
    [사용단위] nvarchar(80) NULL,
    CONSTRAINT [PK_판정요청_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_판정요청_1] UNIQUE NONCLUSTERED ([요청키]),
    CONSTRAINT [CK_판정요청_1] CHECK ([검증상태] IN (N'대기', N'검증', N'보류', N'실패')),
    CONSTRAINT [CK_판정요청_2] CHECK ([사용량] >= 0),
    CONSTRAINT [CK_판정요청_3] CHECK (([판본] IS NULL AND [채팅] IS NOT NULL) OR ([판본] IS NOT NULL AND [채팅] IS NULL))
);

-- 16. 문안 · 서버 연동
-- 검토할 문구와 수신 대상의 한 버전을 나타낸다. 근거 B-021, B-022, B-025, B-032, B-038의 도출표 단계 참조.
CREATE TABLE [dbo].[문안]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [문안키] uniqueidentifier NOT NULL,
    [판번호] int NOT NULL,
    [판정] bigint NULL,
    [문의] bigint NULL,
    [행사] bigint NULL,
    [대상종류] nvarchar(80) NOT NULL,
    [대상키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [내용] nvarchar(max) NOT NULL,
    [작성시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_문안_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_문안_1] UNIQUE NONCLUSTERED ([문안키], [판번호]),
    CONSTRAINT [CK_문안_1] CHECK ([판번호] > 0)
);

-- 17. 문안심사 · 서버 연동
-- 대상과 문안 판본에 대한 검토 한 번을 나타낸다. 근거 B-022, B-025, B-037, B-039의 도출표 단계 참조.
CREATE TABLE [dbo].[문안심사]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [문안] bigint NOT NULL,
    [순번] int NOT NULL,
    [검토자] bigint NOT NULL,
    [결정] nvarchar(24) NOT NULL,
    [사유] nvarchar(max) NULL,
    [결정시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_문안심사_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_문안심사_1] UNIQUE NONCLUSTERED ([문안], [순번]),
    CONSTRAINT [CK_문안심사_1] CHECK ([순번] > 0),
    CONSTRAINT [CK_문안심사_2] CHECK ([결정] IN (N'승인', N'반려'))
);

-- 18. 전송 · 서버 연동
-- 한 대상에 한 번 전달하려는 업무 의도를 나타낸다. 근거 B-022, B-025, B-031, B-032, B-033, B-035, B-037, B-038, B-039, B-040, B-041, B-042의 도출표 단계 참조.
CREATE TABLE [dbo].[전송]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [전송키] uniqueidentifier NOT NULL,
    [문안] bigint NULL,
    [심사] bigint NULL,
    [방송] bigint NULL,
    [대상키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [유형] nvarchar(80) NOT NULL,
    [원인참조] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [발생시각] datetime2(3) NOT NULL,
    [만료시각] datetime2(3) NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_전송_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_전송_1] UNIQUE NONCLUSTERED ([전송키]),
    CONSTRAINT [UQ_전송_2] UNIQUE NONCLUSTERED ([대상키], [유형], [원인참조]),
    CONSTRAINT [CK_전송_1] CHECK ([상태] IN (N'대기', N'전송중', N'성공', N'실패', N'미확인', N'취소'))
);

-- 19. 전송시도 · 서버 연동
-- 실제 전송 시도의 한 상태 관측을 나타낸다. 근거 B-022, B-025, B-031, B-032, B-033, B-035, B-037, B-038, B-039, B-040, B-041, B-042의 도출표 단계 참조.
CREATE TABLE [dbo].[전송시도]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [전송] bigint NOT NULL,
    [시도번호] int NOT NULL,
    [관측번호] int NOT NULL,
    [관측시각] datetime2(3) NOT NULL,
    [결과] nvarchar(24) NOT NULL,
    [외부결과키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NULL,
    [사유] nvarchar(max) NULL,
    CONSTRAINT [PK_전송시도_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_전송시도_1] UNIQUE NONCLUSTERED ([전송], [시도번호], [관측번호]),
    CONSTRAINT [CK_전송시도_1] CHECK ([시도번호] > 0),
    CONSTRAINT [CK_전송시도_2] CHECK ([관측번호] > 0),
    CONSTRAINT [CK_전송시도_3] CHECK ([결과] IN (N'시작', N'성공', N'실패', N'미확인', N'대조완료'))
);

-- 20. 고객 · 상담·제휴
-- 홈페이지에서 식별된 고객 한 명을 나타낸다. 근거 B-009, B-023, B-026, B-028의 도출표 단계 참조.
CREATE TABLE [dbo].[고객]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [출처] bigint NOT NULL,
    [회원키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [표시명] nvarchar(160) NOT NULL,
    [연락참조] nvarchar(180) NULL,
    [가입원문] bigint NULL,
    [가입상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_고객_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_고객_1] UNIQUE NONCLUSTERED ([출처], [회원키]),
    CONSTRAINT [CK_고객_1] CHECK ([가입상태] IN (N'신청', N'승인', N'반려', N'미확인'))
);

-- 21. 가입심사 · 상담·제휴
-- 홈페이지 가입 처리의 한 확인 결과를 나타낸다. 근거 B-028의 도출표 단계 참조.
CREATE TABLE [dbo].[가입심사]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [고객] bigint NOT NULL,
    [처리키] uniqueidentifier NOT NULL,
    [순번] int NOT NULL,
    [심사자] bigint NOT NULL,
    [결정] nvarchar(24) NOT NULL,
    [반영상태] nvarchar(24) NOT NULL,
    [시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_가입심사_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_가입심사_1] UNIQUE NONCLUSTERED ([처리키], [순번]),
    CONSTRAINT [CK_가입심사_1] CHECK ([순번] > 0),
    CONSTRAINT [CK_가입심사_2] CHECK ([결정] IN (N'승인', N'반려')),
    CONSTRAINT [CK_가입심사_3] CHECK ([반영상태] IN (N'요청', N'확인', N'미확인'))
);

-- 22. 체험신청 · 상담·제휴
-- 원본 체험 신청 한 건을 나타낸다. 근거 B-009, B-026, B-062의 도출표 단계 참조.
CREATE TABLE [dbo].[체험신청]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [원문] bigint NOT NULL,
    [고객] bigint NULL,
    [신청시각] datetime2(3) NOT NULL,
    [연락참조] nvarchar(180) NULL,
    [다음연락시각] datetime2(3) NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_체험신청_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_체험신청_1] UNIQUE NONCLUSTERED ([원문]),
    CONSTRAINT [CK_체험신청_1] CHECK ([상태] IN (N'대기', N'확인필요', N'상담중', N'종료'))
);

-- 23. 체험결제 · 상담·제휴
-- 전환 여부를 확인할 신청별 결제 근거를 나타낸다. 근거 B-026, B-062의 도출표 단계 참조.
CREATE TABLE [dbo].[체험결제]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [체험] bigint NOT NULL,
    [결제키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [확인시각] datetime2(3) NOT NULL,
    [결제시각] datetime2(3) NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_체험결제_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_체험결제_1] UNIQUE NONCLUSTERED ([체험], [결제키]),
    CONSTRAINT [CK_체험결제_1] CHECK ([상태] IN (N'결제', N'취소', N'환불'))
);

-- 24. 문의 · 상담·제휴
-- 한 원문 또는 라이브 질문의 상담 건을 나타낸다. 근거 B-006, B-008, B-023, B-024, B-025, B-031, B-062의 도출표 단계 참조.
CREATE TABLE [dbo].[문의]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [원문] bigint NULL,
    [채팅] bigint NULL,
    [고객] bigint NULL,
    [담당자] bigint NULL,
    [접수시각] datetime2(3) NOT NULL,
    [기한] datetime2(3) NULL,
    [해결시각] datetime2(3) NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_문의_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [CK_문의_1] CHECK ([상태] IN (N'미배정', N'대기', N'진행', N'해결')),
    CONSTRAINT [CK_문의_2] CHECK (([원문] IS NULL AND [채팅] IS NOT NULL) OR ([원문] IS NOT NULL AND [채팅] IS NULL))
);

-- 25. 상담경과 · 상담·제휴
-- 문의 또는 체험에 남긴 연락·배정·인계 한 건을 나타낸다. 근거 B-023, B-024, B-025, B-026, B-027의 도출표 단계 참조.
CREATE TABLE [dbo].[상담경과]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [경과키] uniqueidentifier NOT NULL,
    [문의] bigint NULL,
    [체험] bigint NULL,
    [직원] bigint NOT NULL,
    [인수자] bigint NULL,
    [전송] bigint NULL,
    [구분] nvarchar(80) NOT NULL,
    [내용] nvarchar(max) NOT NULL,
    [시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_상담경과_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_상담경과_1] UNIQUE NONCLUSTERED ([경과키]),
    CONSTRAINT [CK_상담경과_1] CHECK (([문의] IS NULL AND [체험] IS NOT NULL) OR ([문의] IS NOT NULL AND [체험] IS NULL))
);

-- 26. 표준답변 · 상담·제휴
-- 반복 질문 문안의 한 버전을 나타낸다. 근거 B-027의 도출표 단계 참조.
CREATE TABLE [dbo].[표준답변]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [질문키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [판번호] int NOT NULL,
    [질문] nvarchar(500) NOT NULL,
    [답변] nvarchar(max) NOT NULL,
    [작성자] bigint NOT NULL,
    [등록시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_표준답변_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_표준답변_1] UNIQUE NONCLUSTERED ([질문키], [판번호]),
    CONSTRAINT [CK_표준답변_1] CHECK ([판번호] > 0)
);

-- 27. 상담평가 · 상담·제휴
-- 실제 전달된 답변에 남긴 평가 한 건을 나타낸다. 근거 B-027의 도출표 단계 참조.
CREATE TABLE [dbo].[상담평가]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [경과] bigint NOT NULL,
    [평가자] bigint NOT NULL,
    [평가시각] datetime2(3) NOT NULL,
    [내부의견] nvarchar(max) NOT NULL,
    [표준답변] bigint NULL,
    CONSTRAINT [PK_상담평가_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_상담평가_1] UNIQUE NONCLUSTERED ([경과], [평가자], [평가시각])
);

-- 28. 제휴계약 · 상담·제휴
-- 제휴사 계약 한 판본을 나타낸다. 근거 B-010, B-029, B-050, B-056의 도출표 단계 참조.
CREATE TABLE [dbo].[제휴계약]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [제휴사키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [계약키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [판번호] int NOT NULL,
    [제휴사명] nvarchar(160) NOT NULL,
    [연락참조] nvarchar(180) NOT NULL,
    [시작일] date NOT NULL,
    [종료일] date NULL,
    [조건] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_제휴계약_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_제휴계약_1] UNIQUE NONCLUSTERED ([제휴사키], [계약키], [판번호]),
    CONSTRAINT [CK_제휴계약_1] CHECK ([판번호] > 0),
    CONSTRAINT [CK_제휴계약_2] CHECK ([종료일] >= [시작일])
);

-- 29. 행사 · 상담·제휴
-- 메일에서 검수할 할인 조건 한 판본을 나타낸다. 근거 B-010, B-021, B-029, B-038의 도출표 단계 참조.
CREATE TABLE [dbo].[행사]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [계약] bigint NOT NULL,
    [판본] bigint NOT NULL,
    [행사키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [상품명] nvarchar(160) NOT NULL,
    [대상] nvarchar(500) NOT NULL,
    [할인코드] nvarchar(80) NULL,
    [조건] nvarchar(max) NOT NULL,
    [시작시각] datetime2(3) NULL,
    [종료시각] datetime2(3) NULL,
    [검수자] bigint NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_행사_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_행사_1] UNIQUE NONCLUSTERED ([판본], [행사키]),
    CONSTRAINT [CK_행사_1] CHECK ([상태] IN (N'대기', N'확인', N'보류', N'만료')),
    CONSTRAINT [CK_행사_2] CHECK ([종료시각] >= [시작시각])
);

-- 30. 채널 · 방송 운영
-- 운영 권한을 확인할 유튜브 채널 하나를 나타낸다. 근거 B-030, B-046의 도출표 단계 참조.
CREATE TABLE [dbo].[채널]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [외부키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [채널명] nvarchar(160) NOT NULL,
    [인증참조] nvarchar(80) NULL,
    [권한확인시각] datetime2(3) NULL,
    [활성여부] bit NOT NULL,
    CONSTRAINT [PK_채널_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_채널_1] UNIQUE NONCLUSTERED ([외부키]),
    CONSTRAINT [CK_채널_1] CHECK (LEN([외부키]) > 0)
);

-- 31. 방송 · 방송 운영
-- 운영 채널의 방송 한 회차를 나타낸다. 근거 B-030, B-033, B-034, B-035, B-042, B-050의 도출표 단계 참조.
CREATE TABLE [dbo].[방송]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [채널] bigint NOT NULL,
    [외부키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [진행자] bigint NOT NULL,
    [제목] nvarchar(500) NOT NULL,
    [시작시각] datetime2(3) NULL,
    [종료시각] datetime2(3) NULL,
    [상태] nvarchar(24) NOT NULL,
    [마지막수신위치] nvarchar(180) NULL,
    CONSTRAINT [PK_방송_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_방송_1] UNIQUE NONCLUSTERED ([채널], [외부키]),
    CONSTRAINT [CK_방송_1] CHECK ([상태] IN (N'준비', N'진행', N'단절', N'종료')),
    CONSTRAINT [CK_방송_2] CHECK ([종료시각] >= [시작시각])
);

-- 32. 채팅사건 · 방송 운영
-- 인사·후원·차단·질문·응모의 처리 근거가 된 사건 한 건을 나타낸다. 근거 B-025, B-031, B-032, B-034, B-035, B-042의 도출표 단계 참조.
CREATE TABLE [dbo].[채팅사건]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [방송] bigint NOT NULL,
    [외부키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [참여키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [유형] nvarchar(80) NOT NULL,
    [발생시각] datetime2(3) NOT NULL,
    [질문내용] nvarchar(max) NULL,
    [조치결과] nvarchar(80) NULL,
    CONSTRAINT [PK_채팅사건_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_채팅사건_1] UNIQUE NONCLUSTERED ([방송], [외부키]),
    CONSTRAINT [CK_채팅사건_1] CHECK (LEN([외부키]) > 0)
);

-- 33. 채팅조치 · 방송 운영
-- 방송 내 인사·차단·낭독에 대한 처리 한 건을 나타낸다. 근거 B-031, B-032, B-042의 도출표 단계 참조.
CREATE TABLE [dbo].[채팅조치]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [방송] bigint NOT NULL,
    [사건] bigint NOT NULL,
    [조치종류] nvarchar(80) NOT NULL,
    [대상키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [전송] bigint NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_채팅조치_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_채팅조치_1] UNIQUE NONCLUSTERED ([방송], [조치종류], [대상키]),
    CONSTRAINT [CK_채팅조치_1] CHECK ([상태] IN (N'대기', N'완료', N'미조치', N'실패'))
);

-- 34. 방송예약 · 방송 운영
-- 공지 또는 지표의 예약 설정 하나를 나타낸다. 근거 B-033, B-037, B-042의 도출표 단계 참조.
CREATE TABLE [dbo].[방송예약]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [방송] bigint NOT NULL,
    [예약키] uniqueidentifier NOT NULL,
    [문안] bigint NULL,
    [발표] bigint NULL,
    [예고초] int NULL,
    [반복초] int NULL,
    [다음시각] datetime2(3) NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_방송예약_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_방송예약_1] UNIQUE NONCLUSTERED ([예약키]),
    CONSTRAINT [CK_방송예약_1] CHECK ([예고초] >= 0),
    CONSTRAINT [CK_방송예약_2] CHECK ([반복초] > 0),
    CONSTRAINT [CK_방송예약_3] CHECK ([상태] IN (N'대기', N'진행', N'중지', N'완료')),
    CONSTRAINT [CK_방송예약_4] CHECK (([발표] IS NOT NULL AND [예고초] IS NOT NULL AND [예고초] IN (10,30,60)) OR ([발표] IS NULL AND [문안] IS NOT NULL AND [예고초] IS NULL))
);

-- 35. 출석 · 방송 운영
-- 방송에서 확인한 참여 사건 한 건을 나타낸다. 근거 B-034의 도출표 단계 참조.
CREATE TABLE [dbo].[출석]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [사건] bigint NOT NULL,
    [확인시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_출석_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_출석_1] UNIQUE NONCLUSTERED ([사건])
);

-- 36. 이벤트 · 방송 운영
-- 방송별 응모 회차 하나를 나타낸다. 근거 B-035의 도출표 단계 참조.
CREATE TABLE [dbo].[이벤트]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [방송] bigint NOT NULL,
    [회차] int NOT NULL,
    [행사명] nvarchar(160) NOT NULL,
    [시작시각] datetime2(3) NOT NULL,
    [마감시각] datetime2(3) NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_이벤트_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_이벤트_1] UNIQUE NONCLUSTERED ([방송], [회차]),
    CONSTRAINT [CK_이벤트_1] CHECK ([회차] > 0),
    CONSTRAINT [CK_이벤트_2] CHECK ([상태] IN (N'진행', N'마감', N'취소'))
);

-- 37. 응모 · 방송 운영
-- 회차에 접수한 응모 사건 하나를 나타낸다. 근거 B-035의 도출표 단계 참조.
CREATE TABLE [dbo].[응모]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [이벤트] bigint NOT NULL,
    [사건] bigint NOT NULL,
    [접수시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_응모_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_응모_1] UNIQUE NONCLUSTERED ([이벤트], [사건])
);

-- 38. 당첨 · 방송 운영
-- 마감 명단에서 선정한 당첨 한 자리를 나타낸다. 근거 B-035의 도출표 단계 참조.
CREATE TABLE [dbo].[당첨]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [이벤트] bigint NOT NULL,
    [순번] int NOT NULL,
    [응모] bigint NOT NULL,
    [추첨시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_당첨_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_당첨_1] UNIQUE NONCLUSTERED ([이벤트], [순번]),
    CONSTRAINT [UQ_당첨_2] UNIQUE NONCLUSTERED ([응모]),
    CONSTRAINT [CK_당첨_1] CHECK ([순번] > 0)
);

-- 39. 당첨발표 · 방송 운영
-- 당첨 결과와 발표 전송의 연결 하나를 나타낸다. 근거 B-035, B-036의 도출표 단계 참조.
CREATE TABLE [dbo].[당첨발표]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [당첨] bigint NOT NULL,
    [전송] bigint NOT NULL,
    [확인시각] datetime2(3) NULL,
    CONSTRAINT [PK_당첨발표_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_당첨발표_1] UNIQUE NONCLUSTERED ([당첨])
);

-- 40. 경품지급 · 방송 운영
-- 발표 확인된 당첨의 경품 하나를 나타낸다. 근거 B-036의 도출표 단계 참조.
CREATE TABLE [dbo].[경품지급]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [발표] bigint NOT NULL,
    [품목번호] int NOT NULL,
    [품목명] nvarchar(160) NOT NULL,
    [수령참조] nvarchar(180) NULL,
    [담당자] bigint NOT NULL,
    [발송시각] datetime2(3) NULL,
    [수령시각] datetime2(3) NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_경품지급_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_경품지급_1] UNIQUE NONCLUSTERED ([발표], [품목번호]),
    CONSTRAINT [CK_경품지급_1] CHECK ([품목번호] > 0),
    CONSTRAINT [CK_경품지급_2] CHECK ([상태] IN (N'대기', N'발송', N'수령', N'보류')),
    CONSTRAINT [CK_경품지급_3] CHECK ([수령시각] IS NULL OR ([발송시각] IS NOT NULL AND [수령시각] >= [발송시각]))
);

-- 41. 돌파감시 · 방송 운영
-- 방송에서 선택한 종목별 감시 방향 하나를 나타낸다. 근거 B-041, B-042의 도출표 단계 참조.
CREATE TABLE [dbo].[돌파감시]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [방송] bigint NOT NULL,
    [시장] nvarchar(80) NOT NULL,
    [종목] nvarchar(80) NOT NULL,
    [방향] nvarchar(24) NOT NULL,
    [활성여부] bit NOT NULL,
    [최근근거] bigint NULL,
    [직전충족] bit NULL,
    CONSTRAINT [PK_돌파감시_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_돌파감시_1] UNIQUE NONCLUSTERED ([방송], [시장], [종목], [방향]),
    CONSTRAINT [CK_돌파감시_1] CHECK ([방향] IN (N'고점', N'저점'))
);

-- 42. 직원 · 직원 권한
-- 사내 계정 한 개를 나타낸다. 근거 B-044, B-045, B-046, B-059, B-060의 도출표 단계 참조.
CREATE TABLE [dbo].[직원]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [로그인명] nvarchar(80) NOT NULL,
    [성명] nvarchar(160) NOT NULL,
    [연락처참조] nvarchar(180) NULL,
    [담당업무] nvarchar(500) NULL,
    [인증참조] nvarchar(180) NULL,
    [상태] nvarchar(24) NOT NULL,
    [등록시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_직원_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_직원_1] UNIQUE NONCLUSTERED ([로그인명]),
    CONSTRAINT [CK_직원_1] CHECK ([상태] IN (N'대기', N'승인', N'반려', N'중지'))
);

-- 43. 인증요청 · 직원 권한
-- 초대·복구·추가 인증 요청 한 건을 나타낸다. 근거 B-044, B-045의 도출표 단계 참조.
CREATE TABLE [dbo].[인증요청]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [요청키] uniqueidentifier NOT NULL,
    [목적] nvarchar(24) NOT NULL,
    [대상참조] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [직원] bigint NULL,
    [만료시각] datetime2(3) NOT NULL,
    [사용시각] datetime2(3) NULL,
    [회수시각] datetime2(3) NULL,
    [실패횟수] int NOT NULL,
    CONSTRAINT [PK_인증요청_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_인증요청_1] UNIQUE NONCLUSTERED ([요청키]),
    CONSTRAINT [CK_인증요청_1] CHECK ([목적] IN (N'초대', N'복구', N'추가인증')),
    CONSTRAINT [CK_인증요청_2] CHECK ([실패횟수] >= 0)
);

-- 44. 세션 · 직원 권한
-- 승인된 로그인 세션 한 건을 나타낸다. 근거 B-045, B-046의 도출표 단계 참조.
CREATE TABLE [dbo].[세션]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [세션참조] uniqueidentifier NOT NULL,
    [직원] bigint NOT NULL,
    [시작시각] datetime2(3) NOT NULL,
    [만료시각] datetime2(3) NOT NULL,
    [종료시각] datetime2(3) NULL,
    [추가인증시각] datetime2(3) NULL,
    CONSTRAINT [PK_세션_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_세션_1] UNIQUE NONCLUSTERED ([세션참조]),
    CONSTRAINT [CK_세션_1] CHECK ([만료시각] > [시작시각]),
    CONSTRAINT [CK_세션_2] CHECK ([종료시각] >= [시작시각])
);

-- 45. 접근부여 · 직원 권한
-- 특정 직원의 역할과 대상 범위 한 조합을 나타낸다. 근거 B-043, B-044, B-046의 도출표 단계 참조.
CREATE TABLE [dbo].[접근부여]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [직원] bigint NOT NULL,
    [역할] nvarchar(80) NOT NULL,
    [범위] nvarchar(80) NOT NULL,
    [채널] bigint NULL,
    [허용여부] bit NOT NULL,
    [변경시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_접근부여_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_접근부여_1] UNIQUE NONCLUSTERED ([직원], [역할], [범위]),
    CONSTRAINT [CK_접근부여_1] CHECK (LEN([역할]) > 0)
);

-- 46. 접근이력 · 직원 권한
-- 접속·심사·권한 변경 시도 한 번을 나타낸다. 근거 B-044, B-045, B-046의 도출표 단계 참조.
CREATE TABLE [dbo].[접근이력]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [사건키] uniqueidentifier NOT NULL,
    [대상직원] bigint NULL,
    [처리자] bigint NULL,
    [행위] nvarchar(80) NOT NULL,
    [대상참조] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [결과] nvarchar(80) NOT NULL,
    [이전범위] nvarchar(500) NULL,
    [이후범위] nvarchar(500) NULL,
    [발생시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_접근이력_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_접근이력_1] UNIQUE NONCLUSTERED ([사건키]),
    CONSTRAINT [CK_접근이력_1] CHECK (LEN([행위]) > 0)
);

-- 47. 업무요청 · 협업·제작
-- 기한이 있는 업무 한 건을 나타낸다. 근거 B-047, B-052, B-054, B-063의 도출표 단계 참조.
CREATE TABLE [dbo].[업무요청]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [요청키] uniqueidentifier NOT NULL,
    [요청자] bigint NOT NULL,
    [담당자] bigint NULL,
    [제목] nvarchar(500) NOT NULL,
    [내용] nvarchar(max) NOT NULL,
    [기한] datetime2(3) NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_업무요청_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_업무요청_1] UNIQUE NONCLUSTERED ([요청키]),
    CONSTRAINT [CK_업무요청_1] CHECK ([상태] IN (N'미배정', N'진행', N'검수', N'완료')),
    CONSTRAINT [CK_업무요청_2] CHECK (([상태] = N'미배정' AND [담당자] IS NULL) OR ([상태] <> N'미배정' AND [담당자] IS NOT NULL))
);

-- 48. 업무기록 · 협업·제작
-- 요청에 연결한 댓글·인계·결정·보류 한 건을 나타낸다. 근거 B-047, B-048의 도출표 단계 참조.
CREATE TABLE [dbo].[업무기록]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [업무] bigint NOT NULL,
    [순번] int NOT NULL,
    [작성자] bigint NOT NULL,
    [구분] nvarchar(80) NOT NULL,
    [내용] nvarchar(max) NOT NULL,
    [기록시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_업무기록_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_업무기록_1] UNIQUE NONCLUSTERED ([업무], [순번]),
    CONSTRAINT [CK_업무기록_1] CHECK ([순번] > 0)
);

-- 49. 자료판본 · 협업·제작
-- 자료 또는 증빙의 접근 제한된 한 버전을 나타낸다. 근거 B-048, B-051, B-052, B-053, B-055, B-060, B-068의 도출표 단계 참조.
CREATE TABLE [dbo].[자료판본]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [자료키] uniqueidentifier NOT NULL,
    [판번호] int NOT NULL,
    [구분] nvarchar(80) NOT NULL,
    [제목] nvarchar(500) NOT NULL,
    [보관참조] nvarchar(2048) NOT NULL,
    [형식] nvarchar(80) NULL,
    [바이트수] bigint NULL,
    [공개범위] nvarchar(80) NOT NULL,
    [등록자] bigint NOT NULL,
    [등록시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_자료판본_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_자료판본_1] UNIQUE NONCLUSTERED ([자료키], [판번호]),
    CONSTRAINT [CK_자료판본_1] CHECK ([판번호] > 0),
    CONSTRAINT [CK_자료판본_2] CHECK ([바이트수] >= 0)
);

-- 50. 공지확인 · 협업·제작
-- 직원이 사내 공지 판본을 처음 연 사실을 나타낸다. 근거 B-048의 도출표 단계 참조.
CREATE TABLE [dbo].[공지확인]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [자료] bigint NOT NULL,
    [직원] bigint NOT NULL,
    [확인시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_공지확인_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_공지확인_1] UNIQUE NONCLUSTERED ([자료], [직원])
);

-- 51. 결재요청 · 협업·제작
-- 지정 순서로 제출한 문서 한 건을 나타낸다. 근거 B-049의 도출표 단계 참조.
CREATE TABLE [dbo].[결재요청]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [자료] bigint NOT NULL,
    [신청자] bigint NOT NULL,
    [제출키] uniqueidentifier NOT NULL,
    [제출시각] datetime2(3) NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_결재요청_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_결재요청_1] UNIQUE NONCLUSTERED ([제출키]),
    CONSTRAINT [CK_결재요청_1] CHECK ([상태] IN (N'진행', N'반려', N'완료'))
);

-- 52. 결재단계 · 협업·제작
-- 요청의 한 순서에 배정한 결재자를 나타낸다. 근거 B-049의 도출표 단계 참조.
CREATE TABLE [dbo].[결재단계]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [요청] bigint NOT NULL,
    [순번] int NOT NULL,
    [결재자] bigint NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    [사유] nvarchar(max) NULL,
    [처리시각] datetime2(3) NULL,
    CONSTRAINT [PK_결재단계_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_결재단계_1] UNIQUE NONCLUSTERED ([요청], [순번]),
    CONSTRAINT [CK_결재단계_1] CHECK ([순번] > 0),
    CONSTRAINT [CK_결재단계_2] CHECK ([상태] IN (N'대기', N'승인', N'반려'))
);

-- 53. 일정 · 협업·제작
-- 촬영·방송·협찬·예약 일정 하나를 나타낸다. 근거 B-050, B-051의 도출표 단계 참조.
CREATE TABLE [dbo].[일정]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [일정키] uniqueidentifier NOT NULL,
    [구분] nvarchar(80) NOT NULL,
    [등록자] bigint NOT NULL,
    [진행자] bigint NULL,
    [채널] bigint NULL,
    [방송] bigint NULL,
    [계약] bigint NULL,
    [장소] nvarchar(80) NULL,
    [시작시각] datetime2(3) NOT NULL,
    [종료시각] datetime2(3) NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_일정_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_일정_1] UNIQUE NONCLUSTERED ([일정키]),
    CONSTRAINT [CK_일정_1] CHECK ([상태] IN (N'예정', N'취소', N'완료')),
    CONSTRAINT [CK_일정_2] CHECK ([종료시각] > [시작시각])
);

-- 54. 일정동기화 · 협업·제작
-- 사내 일정의 외부 달력별 반영 상태를 나타낸다. 근거 B-050의 도출표 단계 참조.
CREATE TABLE [dbo].[일정동기화]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [일정] bigint NOT NULL,
    [달력키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [외부키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NULL,
    [마지막확인] datetime2(3) NULL,
    [상태] nvarchar(24) NOT NULL,
    [사유] nvarchar(max) NULL,
    CONSTRAINT [PK_일정동기화_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_일정동기화_1] UNIQUE NONCLUSTERED ([일정], [달력키]),
    CONSTRAINT [CK_일정동기화_1] CHECK ([상태] IN (N'대기', N'반영', N'실패'))
);

-- 55. 진행항목 · 협업·제작
-- 방송 준비 또는 진행 순서 한 칸을 나타낸다. 근거 B-051의 도출표 단계 참조.
CREATE TABLE [dbo].[진행항목]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [일정] bigint NOT NULL,
    [구분] nvarchar(80) NOT NULL,
    [순번] int NOT NULL,
    [내용] nvarchar(500) NOT NULL,
    [자료] bigint NULL,
    [완료여부] bit NOT NULL,
    CONSTRAINT [PK_진행항목_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_진행항목_1] UNIQUE NONCLUSTERED ([일정], [구분], [순번]),
    CONSTRAINT [CK_진행항목_1] CHECK ([순번] > 0)
);

-- 56. 영상 · 협업·제작
-- 제작 업무에 배정된 영상 하나를 나타낸다. 근거 B-052, B-053, B-054, B-062의 도출표 단계 참조.
CREATE TABLE [dbo].[영상]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [업무] bigint NOT NULL,
    [기획자] bigint NOT NULL,
    [목적] nvarchar(max) NOT NULL,
    [원본] bigint NOT NULL,
    [대본] bigint NOT NULL,
    [제작시작] datetime2(3) NOT NULL,
    [납기] datetime2(3) NOT NULL,
    [게시예정] datetime2(3) NOT NULL,
    [편집완료] datetime2(3) NULL,
    CONSTRAINT [PK_영상_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_영상_1] UNIQUE NONCLUSTERED ([업무])
);

-- 57. 편집본 · 협업·제작
-- 검수에 제출한 영상 버전 한 건을 나타낸다. 근거 B-053, B-054의 도출표 단계 참조.
CREATE TABLE [dbo].[편집본]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [영상] bigint NOT NULL,
    [판번호] int NOT NULL,
    [파일] bigint NOT NULL,
    [썸네일] bigint NOT NULL,
    [제출자] bigint NOT NULL,
    [제출시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_편집본_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_편집본_1] UNIQUE NONCLUSTERED ([영상], [판번호]),
    CONSTRAINT [CK_편집본_1] CHECK ([판번호] > 0)
);

-- 58. 검수요청 · 협업·제작
-- 지정 버전에 대한 검토 요청 한 번을 나타낸다. 근거 B-047, B-053의 도출표 단계 참조.
CREATE TABLE [dbo].[검수요청]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [요청키] uniqueidentifier NOT NULL,
    [업무] bigint NOT NULL,
    [편집본] bigint NULL,
    [자료] bigint NULL,
    [검토자] bigint NOT NULL,
    [요청시각] datetime2(3) NOT NULL,
    [결과] nvarchar(24) NOT NULL,
    [사유] nvarchar(max) NULL,
    [처리시각] datetime2(3) NULL,
    CONSTRAINT [PK_검수요청_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_검수요청_1] UNIQUE NONCLUSTERED ([요청키]),
    CONSTRAINT [CK_검수요청_1] CHECK ([결과] IN (N'대기', N'승인', N'반려')),
    CONSTRAINT [CK_검수요청_2] CHECK (([편집본] IS NULL AND [자료] IS NOT NULL) OR ([편집본] IS NOT NULL AND [자료] IS NULL))
);

-- 59. 수정의견 · 협업·제작
-- 검수본의 특정 시점에 관한 의견 하나를 나타낸다. 근거 B-053의 도출표 단계 참조.
CREATE TABLE [dbo].[수정의견]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [검수] bigint NOT NULL,
    [순번] int NOT NULL,
    [위치밀리초] bigint NOT NULL,
    [의견] nvarchar(max) NOT NULL,
    [반영본] bigint NULL,
    CONSTRAINT [PK_수정의견_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_수정의견_1] UNIQUE NONCLUSTERED ([검수], [순번]),
    CONSTRAINT [CK_수정의견_1] CHECK ([순번] > 0),
    CONSTRAINT [CK_수정의견_2] CHECK ([위치밀리초] >= 0)
);

-- 60. 영상게시 · 협업·제작
-- 승인된 버전의 실제 채널 발행 한 건을 나타낸다. 근거 B-054의 도출표 단계 참조.
CREATE TABLE [dbo].[영상게시]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [검수] bigint NOT NULL,
    [채널] bigint NOT NULL,
    [게시키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [주소] nvarchar(2048) NOT NULL,
    [발행시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_영상게시_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_영상게시_1] UNIQUE NONCLUSTERED ([채널], [게시키]),
    CONSTRAINT [CK_영상게시_1] CHECK (LEN([게시키]) > 0)
);

-- 61. 쇼츠구간 · 협업·제작
-- 재편집 요청의 원본 구간 하나를 나타낸다. 근거 B-054의 도출표 단계 참조.
CREATE TABLE [dbo].[쇼츠구간]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [영상] bigint NOT NULL,
    [업무] bigint NOT NULL,
    [시작밀리초] bigint NOT NULL,
    [종료밀리초] bigint NOT NULL,
    CONSTRAINT [PK_쇼츠구간_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_쇼츠구간_1] UNIQUE NONCLUSTERED ([업무], [시작밀리초]),
    CONSTRAINT [CK_쇼츠구간_1] CHECK ([시작밀리초] >= 0),
    CONSTRAINT [CK_쇼츠구간_2] CHECK ([종료밀리초] >= 0),
    CONSTRAINT [CK_쇼츠구간_3] CHECK ([종료밀리초] > [시작밀리초])
);

-- 62. 지출 · 재무·자산
-- 직원이 제출한 비용 한 건을 나타낸다. 근거 B-055, B-057, B-064의 도출표 단계 참조.
CREATE TABLE [dbo].[지출]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [제출키] uniqueidentifier NOT NULL,
    [신청자] bigint NOT NULL,
    [지출일] date NOT NULL,
    [금액] decimal(19,4) NOT NULL,
    [통화] nvarchar(80) NOT NULL,
    [증빙] bigint NULL,
    [예산] bigint NULL,
    [구독] bigint NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_지출_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_지출_1] UNIQUE NONCLUSTERED ([제출키]),
    CONSTRAINT [CK_지출_1] CHECK ([상태] IN (N'신청', N'보완', N'승인')),
    CONSTRAINT [CK_지출_2] CHECK ([금액] > 0 AND ([상태] <> N'승인' OR [증빙] IS NOT NULL))
);

-- 63. 지출심사 · 재무·자산
-- 지출에 대한 승인 또는 보완 의견 한 건을 나타낸다. 근거 B-055의 도출표 단계 참조.
CREATE TABLE [dbo].[지출심사]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [지출] bigint NOT NULL,
    [순번] int NOT NULL,
    [증빙] bigint NULL,
    [심사자] bigint NOT NULL,
    [심사시각] datetime2(3) NOT NULL,
    [결정] nvarchar(24) NOT NULL,
    [사유] nvarchar(max) NULL,
    CONSTRAINT [PK_지출심사_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_지출심사_1] UNIQUE NONCLUSTERED ([지출], [순번]),
    CONSTRAINT [CK_지출심사_1] CHECK ([순번] > 0),
    CONSTRAINT [CK_지출심사_2] CHECK ([결정] IN (N'승인', N'보완')),
    CONSTRAINT [CK_지출심사_3] CHECK (([결정] = N'승인' AND [증빙] IS NOT NULL) OR ([결정] = N'보완' AND [사유] IS NOT NULL))
);

-- 64. 지급내역 · 재무·자산
-- 지출에 대응하는 실제 지급 한 건을 나타낸다. 근거 B-055, B-064의 도출표 단계 참조.
CREATE TABLE [dbo].[지급내역]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [심사] bigint NOT NULL,
    [지급키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [지급시각] datetime2(3) NOT NULL,
    [금액] decimal(19,4) NOT NULL,
    [통화] nvarchar(80) NOT NULL,
    [확인자] bigint NOT NULL,
    CONSTRAINT [PK_지급내역_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_지급내역_1] UNIQUE NONCLUSTERED ([지급키]),
    CONSTRAINT [CK_지급내역_1] CHECK ([금액] > 0)
);

-- 65. 회계연계 · 재무·자산
-- 실지급별 전표 또는 세무 자료의 연계 결과를 나타낸다. 근거 B-055의 도출표 단계 참조.
CREATE TABLE [dbo].[회계연계]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [지급] bigint NOT NULL,
    [종류] nvarchar(80) NOT NULL,
    [대상키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NULL,
    [상태] nvarchar(24) NOT NULL,
    [확인시각] datetime2(3) NULL,
    [사유] nvarchar(max) NULL,
    CONSTRAINT [PK_회계연계_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_회계연계_1] UNIQUE NONCLUSTERED ([지급], [종류]),
    CONSTRAINT [CK_회계연계_1] CHECK ([상태] IN (N'대기', N'연결', N'실패'))
);

-- 66. 제휴거래 · 재무·자산
-- 매출·환불·입금 원천 거래 한 건을 나타낸다. 근거 B-056, B-062의 도출표 단계 참조.
CREATE TABLE [dbo].[제휴거래]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [계약] bigint NOT NULL,
    [거래키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [구분] nvarchar(24) NOT NULL,
    [금액] decimal(19,4) NOT NULL,
    [통화] nvarchar(80) NOT NULL,
    [발생시각] datetime2(3) NOT NULL,
    [원거래] bigint NULL,
    CONSTRAINT [PK_제휴거래_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_제휴거래_1] UNIQUE NONCLUSTERED ([계약], [거래키]),
    CONSTRAINT [CK_제휴거래_1] CHECK ([구분] IN (N'매출', N'환불', N'입금')),
    CONSTRAINT [CK_제휴거래_2] CHECK ([금액] > 0)
);

-- 67. 정산대조 · 재무·자산
-- 계약별 정산 기간의 차이 검토 한 번을 나타낸다. 근거 B-056의 도출표 단계 참조.
CREATE TABLE [dbo].[정산대조]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [계약] bigint NOT NULL,
    [시작일] date NOT NULL,
    [종료일] date NOT NULL,
    [통화] nvarchar(80) NOT NULL,
    [검토시각] datetime2(3) NOT NULL,
    [담당자] bigint NOT NULL,
    [상담자] bigint NULL,
    [차액] decimal(19,4) NOT NULL,
    [사유] nvarchar(max) NULL,
    CONSTRAINT [PK_정산대조_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_정산대조_1] UNIQUE NONCLUSTERED ([계약], [시작일], [종료일], [통화], [검토시각]),
    CONSTRAINT [CK_정산대조_1] CHECK ([종료일] >= [시작일])
);

-- 68. 구독 · 재무·자산
-- 비용과 갱신을 추적하는 서비스 계약 한 건을 나타낸다. 근거 B-057의 도출표 단계 참조.
CREATE TABLE [dbo].[구독]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [계약키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [서비스명] nvarchar(160) NOT NULL,
    [비용] decimal(19,4) NOT NULL,
    [통화] nvarchar(80) NOT NULL,
    [갱신일] date NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_구독_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_구독_1] UNIQUE NONCLUSTERED ([계약키]),
    CONSTRAINT [CK_구독_1] CHECK ([상태] IN (N'유지', N'만료', N'해지'))
);

-- 69. 장비 · 재무·자산
-- 개별 회사 자산 하나를 나타낸다. 근거 B-058, B-060의 도출표 단계 참조.
CREATE TABLE [dbo].[장비]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [자산번호] nvarchar(80) NOT NULL,
    [장비명] nvarchar(160) NOT NULL,
    [사용여부] bit NOT NULL,
    CONSTRAINT [PK_장비_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_장비_1] UNIQUE NONCLUSTERED ([자산번호]),
    CONSTRAINT [CK_장비_1] CHECK (LEN([자산번호]) > 0)
);

-- 70. 장비이동 · 재무·자산
-- 장비 한 대의 반출 또는 반납 사실을 나타낸다. 근거 B-058, B-060의 도출표 단계 참조.
CREATE TABLE [dbo].[장비이동]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [장비] bigint NOT NULL,
    [순번] int NOT NULL,
    [직원] bigint NOT NULL,
    [구분] nvarchar(24) NOT NULL,
    [이동시각] datetime2(3) NOT NULL,
    [요청키] uniqueidentifier NOT NULL,
    CONSTRAINT [PK_장비이동_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_장비이동_1] UNIQUE NONCLUSTERED ([장비], [순번]),
    CONSTRAINT [UQ_장비이동_2] UNIQUE NONCLUSTERED ([요청키]),
    CONSTRAINT [CK_장비이동_1] CHECK ([순번] > 0),
    CONSTRAINT [CK_장비이동_2] CHECK ([구분] IN (N'반출', N'반납'))
);

-- 71. 휴가 · 인사
-- 직원이 신청한 휴가 기간 하나를 나타낸다. 근거 B-059의 도출표 단계 참조.
CREATE TABLE [dbo].[휴가]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [신청키] uniqueidentifier NOT NULL,
    [직원] bigint NOT NULL,
    [시작일] date NOT NULL,
    [종료일] date NOT NULL,
    [대체자] bigint NULL,
    [승인자] bigint NULL,
    [상태] nvarchar(24) NOT NULL,
    [결정시각] datetime2(3) NULL,
    CONSTRAINT [PK_휴가_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_휴가_1] UNIQUE NONCLUSTERED ([신청키]),
    CONSTRAINT [CK_휴가_1] CHECK ([상태] IN (N'신청', N'승인', N'반려', N'취소')),
    CONSTRAINT [CK_휴가_2] CHECK ([종료일] >= [시작일])
);

-- 72. 연차변동 · 인사
-- 부여·차감·복원 한 건을 나타낸다. 근거 B-059의 도출표 단계 참조.
CREATE TABLE [dbo].[연차변동]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [직원] bigint NOT NULL,
    [휴가] bigint NULL,
    [변동키] uniqueidentifier NOT NULL,
    [변동일] date NOT NULL,
    [일수] decimal(28,10) NOT NULL,
    [사유] nvarchar(500) NOT NULL,
    [담당자] bigint NOT NULL,
    CONSTRAINT [PK_연차변동_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_연차변동_1] UNIQUE NONCLUSTERED ([변동키]),
    CONSTRAINT [CK_연차변동_1] CHECK ([일수] <> 0)
);

-- 73. 인사점검 · 인사
-- 입사·퇴사 처리 회차별 확인 항목 하나를 나타낸다. 근거 B-060의 도출표 단계 참조.
CREATE TABLE [dbo].[인사점검]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [직원] bigint NOT NULL,
    [회차키] uniqueidentifier NOT NULL,
    [구분] nvarchar(80) NOT NULL,
    [항목] nvarchar(80) NOT NULL,
    [담당자] bigint NOT NULL,
    [완료시각] datetime2(3) NULL,
    [근거참조] nvarchar(180) NULL,
    CONSTRAINT [PK_인사점검_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_인사점검_1] UNIQUE NONCLUSTERED ([직원], [회차키], [항목]),
    CONSTRAINT [CK_인사점검_1] CHECK (LEN([구분]) > 0)
);

-- 74. 근로계약 · 인사
-- 직원별 적용일이 있는 계약서 한 판본을 나타낸다. 근거 B-060의 도출표 단계 참조.
CREATE TABLE [dbo].[근로계약]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [직원] bigint NOT NULL,
    [적용일] date NOT NULL,
    [판번호] int NOT NULL,
    [자료] bigint NOT NULL,
    CONSTRAINT [PK_근로계약_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_근로계약_1] UNIQUE NONCLUSTERED ([직원], [적용일], [판번호]),
    CONSTRAINT [CK_근로계약_1] CHECK ([판번호] > 0)
);

-- 75. 근무기록 · 인사
-- 한 직원의 연속 근무 구간을 나타낸다. 근거 B-061의 도출표 단계 참조.
CREATE TABLE [dbo].[근무기록]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [직원] bigint NOT NULL,
    [방송] bigint NULL,
    [시작시각] datetime2(3) NOT NULL,
    [종료시각] datetime2(3) NULL,
    CONSTRAINT [PK_근무기록_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_근무기록_1] UNIQUE NONCLUSTERED ([직원], [시작시각]),
    CONSTRAINT [CK_근무기록_1] CHECK ([종료시각] >= [시작시각])
);

-- 76. 급여대조 · 인사
-- 월별 직원 명세와 원천 지급 자료의 연결 한 건을 나타낸다. 근거 B-061의 도출표 단계 참조.
CREATE TABLE [dbo].[급여대조]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [직원] bigint NOT NULL,
    [지급월] date NOT NULL,
    [명세] bigint NOT NULL,
    [지급참조] nvarchar(180) NOT NULL,
    [원천직원키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [원천지급월] date NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_급여대조_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_급여대조_1] UNIQUE NONCLUSTERED ([직원], [지급월], [명세]),
    CONSTRAINT [CK_급여대조_1] CHECK ([상태] IN (N'대기', N'일치', N'불일치')),
    CONSTRAINT [CK_급여대조_2] CHECK (DAY([지급월]) = 1)
);

-- 77. 개인평가 · 인사
-- 직원의 평가 회차 한 건을 나타낸다. 근거 B-065의 도출표 단계 참조.
CREATE TABLE [dbo].[개인평가]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [직원] bigint NOT NULL,
    [회차키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [평가자] bigint NOT NULL,
    [결과] nvarchar(max) NOT NULL,
    [등록시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_개인평가_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_개인평가_1] UNIQUE NONCLUSTERED ([직원], [회차키]),
    CONSTRAINT [CK_개인평가_1] CHECK (LEN([회차키]) > 0)
);

-- 78. 평가이의 · 인사
-- 평가 한 건에 대한 이의 한 번을 나타낸다. 근거 B-065의 도출표 단계 참조.
CREATE TABLE [dbo].[평가이의]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [평가] bigint NOT NULL,
    [순번] int NOT NULL,
    [신청시각] datetime2(3) NOT NULL,
    [신청내용] nvarchar(max) NOT NULL,
    [처리자] bigint NULL,
    [처리결과] nvarchar(max) NULL,
    [처리시각] datetime2(3) NULL,
    CONSTRAINT [PK_평가이의_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_평가이의_1] UNIQUE NONCLUSTERED ([평가], [순번]),
    CONSTRAINT [CK_평가이의_1] CHECK ([순번] > 0)
);

-- 79. 채널관측 · 실적·목표
-- 채널의 특정 시각 조회·구독 집계 표본을 나타낸다. 근거 B-062의 도출표 단계 참조.
CREATE TABLE [dbo].[채널관측]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [채널] bigint NOT NULL,
    [관측시각] datetime2(3) NOT NULL,
    [조회수] bigint NOT NULL,
    [구독자수] bigint NOT NULL,
    [원천참조] nvarchar(180) NOT NULL,
    CONSTRAINT [PK_채널관측_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_채널관측_1] UNIQUE NONCLUSTERED ([채널], [관측시각]),
    CONSTRAINT [CK_채널관측_1] CHECK ([조회수] >= 0),
    CONSTRAINT [CK_채널관측_2] CHECK ([구독자수] >= 0)
);

-- 80. 지표정의 · 실적·목표
-- KPI의 적용 산식 한 버전을 나타낸다. 근거 B-063의 도출표 단계 참조.
CREATE TABLE [dbo].[지표정의]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [지표코드] nvarchar(80) NOT NULL,
    [판번호] int NOT NULL,
    [지표명] nvarchar(160) NOT NULL,
    [단위] nvarchar(80) NOT NULL,
    [집계방식] nvarchar(80) NOT NULL,
    [산식] nvarchar(max) NOT NULL,
    [적용일] date NOT NULL,
    CONSTRAINT [PK_지표정의_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_지표정의_1] UNIQUE NONCLUSTERED ([지표코드], [판번호]),
    CONSTRAINT [CK_지표정의_1] CHECK ([판번호] > 0)
);

-- 81. 월목표 · 실적·목표
-- 채널별 월간 목표의 한 변경본을 나타낸다. 근거 B-063의 도출표 단계 참조.
CREATE TABLE [dbo].[월목표]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [채널] bigint NOT NULL,
    [지표] bigint NOT NULL,
    [기준월] date NOT NULL,
    [판번호] int NOT NULL,
    [목표값] decimal(28,10) NOT NULL,
    [변경자] bigint NOT NULL,
    [변경시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_월목표_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_월목표_1] UNIQUE NONCLUSTERED ([채널], [지표], [기준월], [판번호]),
    CONSTRAINT [CK_월목표_1] CHECK ([판번호] > 0),
    CONSTRAINT [CK_월목표_2] CHECK (DAY([기준월]) = 1)
);

-- 82. 미달대응 · 실적·목표
-- 목표 미달에 대한 후속 과제 하나를 나타낸다. 근거 B-063의 도출표 단계 참조.
CREATE TABLE [dbo].[미달대응]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [목표] bigint NOT NULL,
    [업무] bigint NOT NULL,
    [원인] nvarchar(max) NOT NULL,
    [기준일] date NOT NULL,
    CONSTRAINT [PK_미달대응_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_미달대응_1] UNIQUE NONCLUSTERED ([목표], [업무])
);

-- 83. 제작예산 · 실적·목표
-- 분기별 제작비 배정 항목 한 건을 나타낸다. 근거 B-064의 도출표 단계 참조.
CREATE TABLE [dbo].[제작예산]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [연도] int NOT NULL,
    [분기] int NOT NULL,
    [항목] nvarchar(80) NOT NULL,
    [진행자] bigint NOT NULL,
    [배정액] decimal(19,4) NOT NULL,
    [통화] nvarchar(80) NOT NULL,
    CONSTRAINT [PK_제작예산_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_제작예산_1] UNIQUE NONCLUSTERED ([연도], [분기], [항목], [진행자], [통화]),
    CONSTRAINT [CK_제작예산_1] CHECK ([연도] > 0),
    CONSTRAINT [CK_제작예산_2] CHECK ([분기] > 0),
    CONSTRAINT [CK_제작예산_3] CHECK ([분기] BETWEEN 1 AND 4)
);

-- 84. 매출전망 · 실적·목표
-- 특정 기간과 가정의 추정 결과 한 건을 나타낸다. 근거 B-064의 도출표 단계 참조.
CREATE TABLE [dbo].[매출전망]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [시나리오키] uniqueidentifier NOT NULL,
    [기준시각] datetime2(3) NOT NULL,
    [시작일] date NOT NULL,
    [종료일] date NOT NULL,
    [가정] nvarchar(max) NOT NULL,
    [추정액] decimal(19,4) NOT NULL,
    [통화] nvarchar(80) NOT NULL,
    [작성자] bigint NOT NULL,
    CONSTRAINT [PK_매출전망_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_매출전망_1] UNIQUE NONCLUSTERED ([시나리오키]),
    CONSTRAINT [CK_매출전망_1] CHECK ([종료일] >= [시작일])
);

-- 85. 장애 · 운영 관리
-- 신고 또는 감시로 식별된 장애 한 건을 나타낸다. 근거 B-066의 도출표 단계 참조.
CREATE TABLE [dbo].[장애]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [접수키] uniqueidentifier NOT NULL,
    [신고자] bigint NULL,
    [담당자] bigint NULL,
    [실행] bigint NULL,
    [연결키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NULL,
    [발견시각] datetime2(3) NOT NULL,
    [영향] nvarchar(max) NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_장애_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_장애_1] UNIQUE NONCLUSTERED ([접수키]),
    CONSTRAINT [CK_장애_1] CHECK ([상태] IN (N'접수', N'조치', N'복구', N'재확인'))
);

-- 86. 장애조치 · 운영 관리
-- 장애별 조치와 검증 한 번을 나타낸다. 근거 B-066의 도출표 단계 참조.
CREATE TABLE [dbo].[장애조치]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [장애] bigint NOT NULL,
    [순번] int NOT NULL,
    [처리자] bigint NOT NULL,
    [시각] datetime2(3) NOT NULL,
    [내용] nvarchar(max) NOT NULL,
    [누락건수] int NULL,
    [응답밀리초] int NULL,
    [초당처리량] decimal(28,10) NULL,
    [대기밀리초] int NULL,
    CONSTRAINT [PK_장애조치_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_장애조치_1] UNIQUE NONCLUSTERED ([장애], [순번]),
    CONSTRAINT [CK_장애조치_1] CHECK ([순번] > 0),
    CONSTRAINT [CK_장애조치_2] CHECK ([누락건수] >= 0),
    CONSTRAINT [CK_장애조치_3] CHECK ([응답밀리초] >= 0),
    CONSTRAINT [CK_장애조치_4] CHECK ([대기밀리초] >= 0)
);

-- 87. 운영기준 · 운영 관리
-- 연동별 한도 또는 인증 확인 설정 하나를 나타낸다. 근거 B-067의 도출표 단계 참조.
CREATE TABLE [dbo].[운영기준]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [연동키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [종류] nvarchar(80) NOT NULL,
    [시작일] date NOT NULL,
    [종료일] date NULL,
    [비용한도] decimal(19,4) NULL,
    [통화] nvarchar(80) NULL,
    [인증만료시각] datetime2(3) NULL,
    CONSTRAINT [PK_운영기준_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_운영기준_1] UNIQUE NONCLUSTERED ([연동키], [종류], [시작일]),
    CONSTRAINT [CK_운영기준_1] CHECK ([종료일] >= [시작일])
);

-- 88. 복원시험 · 운영 관리
-- 특정 백업 사본의 복원 검증 한 번을 나타낸다. 근거 B-068의 도출표 단계 참조.
CREATE TABLE [dbo].[복원시험]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [시험키] uniqueidentifier NOT NULL,
    [사본참조] nvarchar(180) NOT NULL,
    [대상] nvarchar(80) NOT NULL,
    [백업시각] datetime2(3) NOT NULL,
    [시작시각] datetime2(3) NOT NULL,
    [종료시각] datetime2(3) NOT NULL,
    [결과] nvarchar(80) NOT NULL,
    [손실시작] datetime2(3) NULL,
    [손실종료] datetime2(3) NULL,
    [담당자] bigint NOT NULL,
    CONSTRAINT [PK_복원시험_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_복원시험_1] UNIQUE NONCLUSTERED ([시험키]),
    CONSTRAINT [CK_복원시험_1] CHECK ([종료시각] >= [시작시각])
);

-- 89. 보관검토 · 운영 관리
-- 자료 종류별 목적과 근거 확인 한 번을 나타낸다. 근거 B-070의 도출표 단계 참조.
CREATE TABLE [dbo].[보관검토]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [자료종류] nvarchar(80) NOT NULL,
    [목적] nvarchar(500) NOT NULL,
    [검토시각] datetime2(3) NOT NULL,
    [검토자] bigint NOT NULL,
    [근거] nvarchar(max) NULL,
    [기한설명] nvarchar(500) NULL,
    [결과] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_보관검토_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_보관검토_1] UNIQUE NONCLUSTERED ([자료종류], [검토시각], [검토자]),
    CONSTRAINT [CK_보관검토_1] CHECK ([결과] IN (N'확인', N'미정'))
);

-- 90. 변경감사 · 운영 관리
-- 수정·취소·중단의 처리 결과 한 건을 나타낸다. 근거 B-022, B-046, B-053, B-055, B-059, B-065, B-070의 도출표 단계 참조.
CREATE TABLE [dbo].[변경감사]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [요청키] uniqueidentifier NOT NULL,
    [대상종류] nvarchar(80) NOT NULL,
    [대상참조] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [이전판본] nvarchar(180) NULL,
    [이후판본] nvarchar(180) NULL,
    [처리자] bigint NOT NULL,
    [사유] nvarchar(max) NOT NULL,
    [시각] datetime2(3) NOT NULL,
    [결과] nvarchar(80) NOT NULL,
    CONSTRAINT [PK_변경감사_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_변경감사_1] UNIQUE NONCLUSTERED ([요청키]),
    CONSTRAINT [CK_변경감사_1] CHECK (LEN([대상종류]) > 0)
);

-- 91. 민감자료접근 · 운영 관리
-- 제한 자료 열람 또는 전달 시도 한 번을 나타낸다. 근거 B-023, B-036, B-048, B-060, B-061, B-065, B-070의 도출표 단계 참조.
CREATE TABLE [dbo].[민감자료접근]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [작업키] uniqueidentifier NOT NULL,
    [처리자] bigint NOT NULL,
    [자료종류] nvarchar(80) NOT NULL,
    [참조키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [목적] nvarchar(500) NOT NULL,
    [전달범위] nvarchar(500) NULL,
    [처리시각] datetime2(3) NOT NULL,
    [결과] nvarchar(80) NOT NULL,
    [장애] bigint NULL,
    CONSTRAINT [PK_민감자료접근_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_민감자료접근_1] UNIQUE NONCLUSTERED ([작업키]),
    CONSTRAINT [CK_민감자료접근_1] CHECK (LEN([자료종류]) > 0)
);

-- 92. 서비스관측 · 운영 관리
-- 연결별 서비스 상태 점검 한 번을 나타낸다. 근거 B-004, B-018, B-066, B-067의 도출표 단계 참조.
CREATE TABLE [dbo].[서비스관측]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [모듈] nvarchar(80) NOT NULL,
    [장비키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [연결키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [관측시각] datetime2(3) NOT NULL,
    [수준] nvarchar(80) NOT NULL,
    [처리밀리초] int NULL,
    [잔여바이트] bigint NULL,
    [상태] nvarchar(80) NOT NULL,
    CONSTRAINT [PK_서비스관측_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_서비스관측_1] UNIQUE NONCLUSTERED ([장비키], [모듈], [연결키], [관측시각]),
    CONSTRAINT [CK_서비스관측_1] CHECK ([처리밀리초] >= 0),
    CONSTRAINT [CK_서비스관측_2] CHECK ([잔여바이트] >= 0)
);

-- 93. 발행제어 · 운영 관리
-- 발행 대상별 중단 또는 재개 설정을 나타낸다. 근거 B-022, B-033, B-039의 도출표 단계 참조.
CREATE TABLE [dbo].[발행제어]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [대상종류] nvarchar(80) NOT NULL,
    [대상키] nvarchar(180) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [중지여부] bit NOT NULL,
    [변경자] bigint NOT NULL,
    [변경시각] datetime2(3) NOT NULL,
    [사유] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_발행제어_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_발행제어_1] UNIQUE NONCLUSTERED ([대상종류], [대상키]),
    CONSTRAINT [CK_발행제어_1] CHECK (LEN([대상종류]) > 0)
);

-- 94. 송출검토 · 운영 관리
-- 지표 또는 속보에 대한 방송별 검토 한 번을 나타낸다. 근거 B-037, B-039의 도출표 단계 참조.
CREATE TABLE [dbo].[송출검토]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [방송] bigint NOT NULL,
    [지표] bigint NULL,
    [기사] bigint NULL,
    [심사] bigint NOT NULL,
    [검토시각] datetime2(3) NOT NULL,
    CONSTRAINT [PK_송출검토_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_송출검토_1] UNIQUE NONCLUSTERED ([심사]),
    CONSTRAINT [CK_송출검토_1] CHECK (([지표] IS NULL AND [기사] IS NOT NULL) OR ([지표] IS NOT NULL AND [기사] IS NULL))
);

-- 95. 실적집계 · 운영 관리
-- 지표별 대상과 기간의 집계 근거 한 번을 나타낸다. 근거 B-062, B-063의 도출표 단계 참조.
CREATE TABLE [dbo].[실적집계]
(
    [ID] bigint IDENTITY(1,1) NOT NULL,
    [지표] bigint NOT NULL,
    [대상키] nvarchar(80) COLLATE Latin1_General_100_BIN2 NOT NULL,
    [시작일] date NOT NULL,
    [종료일] date NOT NULL,
    [집계시각] datetime2(3) NOT NULL,
    [분자] decimal(28,10) NULL,
    [분모] decimal(28,10) NULL,
    [원천참조] nvarchar(180) NOT NULL,
    [상태] nvarchar(24) NOT NULL,
    CONSTRAINT [PK_실적집계_1] PRIMARY KEY CLUSTERED ([ID]),
    CONSTRAINT [UQ_실적집계_1] UNIQUE NONCLUSTERED ([지표], [대상키], [시작일], [종료일], [집계시각]),
    CONSTRAINT [CK_실적집계_1] CHECK ([상태] IN (N'계산', N'누락', N'계산불가')),
    CONSTRAINT [CK_실적집계_2] CHECK ([종료일] >= [시작일])
);

-- 2. 필터 고유 인덱스 및 조회 인덱스
CREATE NONCLUSTERED INDEX [IX_수집실행_1] ON [dbo].[수집실행] ([배정], [시작시각]);
CREATE NONCLUSTERED INDEX [IX_수집구간_1] ON [dbo].[수집구간] ([출처], [상태]);
CREATE NONCLUSTERED INDEX [IX_원문판본_1] ON [dbo].[원문판본] ([수집시각]);
CREATE NONCLUSTERED INDEX [IX_지표발표_1] ON [dbo].[지표발표] ([예정시각]);
CREATE NONCLUSTERED INDEX [IX_시세근거_1] ON [dbo].[시세근거] ([종목], [가격시각]);
CREATE NONCLUSTERED INDEX [IX_통지대기_1] ON [dbo].[통지대기] ([상태], [발생시각]);
CREATE NONCLUSTERED INDEX [IX_판정요청_1] ON [dbo].[판정요청] ([요청시각]);
CREATE NONCLUSTERED INDEX [IX_전송_1] ON [dbo].[전송] ([상태], [발생시각]);
CREATE NONCLUSTERED INDEX [IX_체험신청_1] ON [dbo].[체험신청] ([다음연락시각]);
CREATE UNIQUE NONCLUSTERED INDEX [UQ_문의_1] ON [dbo].[문의] ([원문]) WHERE [원문] IS NOT NULL;
CREATE UNIQUE NONCLUSTERED INDEX [UQ_문의_2] ON [dbo].[문의] ([채팅]) WHERE [채팅] IS NOT NULL;
CREATE NONCLUSTERED INDEX [IX_문의_1] ON [dbo].[문의] ([담당자], [상태], [기한]);
CREATE NONCLUSTERED INDEX [IX_상담경과_1] ON [dbo].[상담경과] ([문의], [시각]);
CREATE NONCLUSTERED INDEX [IX_방송_1] ON [dbo].[방송] ([채널], [시작시각]);
CREATE NONCLUSTERED INDEX [IX_채팅사건_1] ON [dbo].[채팅사건] ([방송], [참여키], [발생시각]);
CREATE NONCLUSTERED INDEX [IX_방송예약_1] ON [dbo].[방송예약] ([상태], [다음시각]);
CREATE NONCLUSTERED INDEX [IX_경품지급_1] ON [dbo].[경품지급] ([담당자], [상태]);
CREATE NONCLUSTERED INDEX [IX_세션_1] ON [dbo].[세션] ([직원], [종료시각]);
CREATE NONCLUSTERED INDEX [IX_접근이력_1] ON [dbo].[접근이력] ([대상직원], [발생시각]);
CREATE NONCLUSTERED INDEX [IX_업무요청_1] ON [dbo].[업무요청] ([담당자], [상태], [기한]);
CREATE NONCLUSTERED INDEX [IX_결재단계_1] ON [dbo].[결재단계] ([결재자], [상태]);
CREATE NONCLUSTERED INDEX [IX_일정_1] ON [dbo].[일정] ([장소], [시작시각]);
CREATE NONCLUSTERED INDEX [IX_검수요청_1] ON [dbo].[검수요청] ([검토자], [결과]);
CREATE NONCLUSTERED INDEX [IX_지출_1] ON [dbo].[지출] ([지출일], [통화]);
CREATE NONCLUSTERED INDEX [IX_제휴거래_1] ON [dbo].[제휴거래] ([계약], [발생시각]);
CREATE NONCLUSTERED INDEX [IX_휴가_1] ON [dbo].[휴가] ([직원], [시작일]);
CREATE NONCLUSTERED INDEX [IX_연차변동_1] ON [dbo].[연차변동] ([직원], [변동일]);
CREATE NONCLUSTERED INDEX [IX_장애_1] ON [dbo].[장애] ([상태], [발견시각]);
CREATE NONCLUSTERED INDEX [IX_민감자료접근_1] ON [dbo].[민감자료접근] ([처리자], [처리시각]);

-- 3. 모든 부모 테이블이 만들어진 후 참조 무결성 적용
ALTER TABLE [dbo].[이용근거] WITH CHECK ADD CONSTRAINT [FK_이용근거_1]
    FOREIGN KEY ([출처]) REFERENCES [dbo].[출처] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[이용근거] WITH CHECK ADD CONSTRAINT [FK_이용근거_2]
    FOREIGN KEY ([확인자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[수집배정] WITH CHECK ADD CONSTRAINT [FK_수집배정_1]
    FOREIGN KEY ([출처]) REFERENCES [dbo].[출처] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[수집실행] WITH CHECK ADD CONSTRAINT [FK_수집실행_1]
    FOREIGN KEY ([배정]) REFERENCES [dbo].[수집배정] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[수집실행] WITH CHECK ADD CONSTRAINT [FK_수집실행_2]
    FOREIGN KEY ([이전실행]) REFERENCES [dbo].[수집실행] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[수집구간] WITH CHECK ADD CONSTRAINT [FK_수집구간_1]
    FOREIGN KEY ([출처]) REFERENCES [dbo].[출처] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[수집구간] WITH CHECK ADD CONSTRAINT [FK_수집구간_2]
    FOREIGN KEY ([실행]) REFERENCES [dbo].[수집실행] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[원문] WITH CHECK ADD CONSTRAINT [FK_원문_1]
    FOREIGN KEY ([출처]) REFERENCES [dbo].[출처] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[원문] WITH CHECK ADD CONSTRAINT [FK_원문_2]
    FOREIGN KEY ([상위원문]) REFERENCES [dbo].[원문] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[원문판본] WITH CHECK ADD CONSTRAINT [FK_원문판본_1]
    FOREIGN KEY ([원문]) REFERENCES [dbo].[원문] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[원문판본] WITH CHECK ADD CONSTRAINT [FK_원문판본_2]
    FOREIGN KEY ([실행]) REFERENCES [dbo].[수집실행] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[수집대조] WITH CHECK ADD CONSTRAINT [FK_수집대조_1]
    FOREIGN KEY ([실행]) REFERENCES [dbo].[수집실행] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[수집대조] WITH CHECK ADD CONSTRAINT [FK_수집대조_2]
    FOREIGN KEY ([판본]) REFERENCES [dbo].[원문판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[기사선별] WITH CHECK ADD CONSTRAINT [FK_기사선별_1]
    FOREIGN KEY ([판본]) REFERENCES [dbo].[원문판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[지표발표] WITH CHECK ADD CONSTRAINT [FK_지표발표_1]
    FOREIGN KEY ([출처]) REFERENCES [dbo].[출처] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[거래일정] WITH CHECK ADD CONSTRAINT [FK_거래일정_1]
    FOREIGN KEY ([출처]) REFERENCES [dbo].[출처] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[시세근거] WITH CHECK ADD CONSTRAINT [FK_시세근거_1]
    FOREIGN KEY ([출처]) REFERENCES [dbo].[출처] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[통지수신] WITH CHECK ADD CONSTRAINT [FK_통지수신_1]
    FOREIGN KEY ([통지]) REFERENCES [dbo].[통지대기] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[판정요청] WITH CHECK ADD CONSTRAINT [FK_판정요청_1]
    FOREIGN KEY ([판본]) REFERENCES [dbo].[원문판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[판정요청] WITH CHECK ADD CONSTRAINT [FK_판정요청_2]
    FOREIGN KEY ([채팅]) REFERENCES [dbo].[채팅사건] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[문안] WITH CHECK ADD CONSTRAINT [FK_문안_1]
    FOREIGN KEY ([판정]) REFERENCES [dbo].[판정요청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[문안] WITH CHECK ADD CONSTRAINT [FK_문안_2]
    FOREIGN KEY ([문의]) REFERENCES [dbo].[문의] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[문안] WITH CHECK ADD CONSTRAINT [FK_문안_3]
    FOREIGN KEY ([행사]) REFERENCES [dbo].[행사] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[문안심사] WITH CHECK ADD CONSTRAINT [FK_문안심사_1]
    FOREIGN KEY ([문안]) REFERENCES [dbo].[문안] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[문안심사] WITH CHECK ADD CONSTRAINT [FK_문안심사_2]
    FOREIGN KEY ([검토자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[전송] WITH CHECK ADD CONSTRAINT [FK_전송_1]
    FOREIGN KEY ([문안]) REFERENCES [dbo].[문안] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[전송] WITH CHECK ADD CONSTRAINT [FK_전송_2]
    FOREIGN KEY ([심사]) REFERENCES [dbo].[문안심사] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[전송] WITH CHECK ADD CONSTRAINT [FK_전송_3]
    FOREIGN KEY ([방송]) REFERENCES [dbo].[방송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[전송시도] WITH CHECK ADD CONSTRAINT [FK_전송시도_1]
    FOREIGN KEY ([전송]) REFERENCES [dbo].[전송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[고객] WITH CHECK ADD CONSTRAINT [FK_고객_1]
    FOREIGN KEY ([출처]) REFERENCES [dbo].[출처] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[고객] WITH CHECK ADD CONSTRAINT [FK_고객_2]
    FOREIGN KEY ([가입원문]) REFERENCES [dbo].[원문] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[가입심사] WITH CHECK ADD CONSTRAINT [FK_가입심사_1]
    FOREIGN KEY ([고객]) REFERENCES [dbo].[고객] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[가입심사] WITH CHECK ADD CONSTRAINT [FK_가입심사_2]
    FOREIGN KEY ([심사자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[체험신청] WITH CHECK ADD CONSTRAINT [FK_체험신청_1]
    FOREIGN KEY ([원문]) REFERENCES [dbo].[원문] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[체험신청] WITH CHECK ADD CONSTRAINT [FK_체험신청_2]
    FOREIGN KEY ([고객]) REFERENCES [dbo].[고객] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[체험결제] WITH CHECK ADD CONSTRAINT [FK_체험결제_1]
    FOREIGN KEY ([체험]) REFERENCES [dbo].[체험신청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[문의] WITH CHECK ADD CONSTRAINT [FK_문의_1]
    FOREIGN KEY ([원문]) REFERENCES [dbo].[원문] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[문의] WITH CHECK ADD CONSTRAINT [FK_문의_2]
    FOREIGN KEY ([채팅]) REFERENCES [dbo].[채팅사건] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[문의] WITH CHECK ADD CONSTRAINT [FK_문의_3]
    FOREIGN KEY ([고객]) REFERENCES [dbo].[고객] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[문의] WITH CHECK ADD CONSTRAINT [FK_문의_4]
    FOREIGN KEY ([담당자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[상담경과] WITH CHECK ADD CONSTRAINT [FK_상담경과_1]
    FOREIGN KEY ([문의]) REFERENCES [dbo].[문의] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[상담경과] WITH CHECK ADD CONSTRAINT [FK_상담경과_2]
    FOREIGN KEY ([체험]) REFERENCES [dbo].[체험신청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[상담경과] WITH CHECK ADD CONSTRAINT [FK_상담경과_3]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[상담경과] WITH CHECK ADD CONSTRAINT [FK_상담경과_4]
    FOREIGN KEY ([인수자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[상담경과] WITH CHECK ADD CONSTRAINT [FK_상담경과_5]
    FOREIGN KEY ([전송]) REFERENCES [dbo].[전송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[표준답변] WITH CHECK ADD CONSTRAINT [FK_표준답변_1]
    FOREIGN KEY ([작성자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[상담평가] WITH CHECK ADD CONSTRAINT [FK_상담평가_1]
    FOREIGN KEY ([경과]) REFERENCES [dbo].[상담경과] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[상담평가] WITH CHECK ADD CONSTRAINT [FK_상담평가_2]
    FOREIGN KEY ([평가자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[상담평가] WITH CHECK ADD CONSTRAINT [FK_상담평가_3]
    FOREIGN KEY ([표준답변]) REFERENCES [dbo].[표준답변] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[행사] WITH CHECK ADD CONSTRAINT [FK_행사_1]
    FOREIGN KEY ([계약]) REFERENCES [dbo].[제휴계약] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[행사] WITH CHECK ADD CONSTRAINT [FK_행사_2]
    FOREIGN KEY ([판본]) REFERENCES [dbo].[원문판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[행사] WITH CHECK ADD CONSTRAINT [FK_행사_3]
    FOREIGN KEY ([검수자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[방송] WITH CHECK ADD CONSTRAINT [FK_방송_1]
    FOREIGN KEY ([채널]) REFERENCES [dbo].[채널] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[방송] WITH CHECK ADD CONSTRAINT [FK_방송_2]
    FOREIGN KEY ([진행자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[채팅사건] WITH CHECK ADD CONSTRAINT [FK_채팅사건_1]
    FOREIGN KEY ([방송]) REFERENCES [dbo].[방송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[채팅조치] WITH CHECK ADD CONSTRAINT [FK_채팅조치_1]
    FOREIGN KEY ([방송]) REFERENCES [dbo].[방송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[채팅조치] WITH CHECK ADD CONSTRAINT [FK_채팅조치_2]
    FOREIGN KEY ([사건]) REFERENCES [dbo].[채팅사건] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[채팅조치] WITH CHECK ADD CONSTRAINT [FK_채팅조치_3]
    FOREIGN KEY ([전송]) REFERENCES [dbo].[전송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[방송예약] WITH CHECK ADD CONSTRAINT [FK_방송예약_1]
    FOREIGN KEY ([방송]) REFERENCES [dbo].[방송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[방송예약] WITH CHECK ADD CONSTRAINT [FK_방송예약_2]
    FOREIGN KEY ([문안]) REFERENCES [dbo].[문안] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[방송예약] WITH CHECK ADD CONSTRAINT [FK_방송예약_3]
    FOREIGN KEY ([발표]) REFERENCES [dbo].[지표발표] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[출석] WITH CHECK ADD CONSTRAINT [FK_출석_1]
    FOREIGN KEY ([사건]) REFERENCES [dbo].[채팅사건] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[이벤트] WITH CHECK ADD CONSTRAINT [FK_이벤트_1]
    FOREIGN KEY ([방송]) REFERENCES [dbo].[방송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[응모] WITH CHECK ADD CONSTRAINT [FK_응모_1]
    FOREIGN KEY ([이벤트]) REFERENCES [dbo].[이벤트] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[응모] WITH CHECK ADD CONSTRAINT [FK_응모_2]
    FOREIGN KEY ([사건]) REFERENCES [dbo].[채팅사건] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[당첨] WITH CHECK ADD CONSTRAINT [FK_당첨_1]
    FOREIGN KEY ([이벤트]) REFERENCES [dbo].[이벤트] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[당첨] WITH CHECK ADD CONSTRAINT [FK_당첨_2]
    FOREIGN KEY ([응모]) REFERENCES [dbo].[응모] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[당첨발표] WITH CHECK ADD CONSTRAINT [FK_당첨발표_1]
    FOREIGN KEY ([당첨]) REFERENCES [dbo].[당첨] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[당첨발표] WITH CHECK ADD CONSTRAINT [FK_당첨발표_2]
    FOREIGN KEY ([전송]) REFERENCES [dbo].[전송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[경품지급] WITH CHECK ADD CONSTRAINT [FK_경품지급_1]
    FOREIGN KEY ([발표]) REFERENCES [dbo].[당첨발표] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[경품지급] WITH CHECK ADD CONSTRAINT [FK_경품지급_2]
    FOREIGN KEY ([담당자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[돌파감시] WITH CHECK ADD CONSTRAINT [FK_돌파감시_1]
    FOREIGN KEY ([방송]) REFERENCES [dbo].[방송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[돌파감시] WITH CHECK ADD CONSTRAINT [FK_돌파감시_2]
    FOREIGN KEY ([최근근거]) REFERENCES [dbo].[시세근거] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[인증요청] WITH CHECK ADD CONSTRAINT [FK_인증요청_1]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[세션] WITH CHECK ADD CONSTRAINT [FK_세션_1]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[접근부여] WITH CHECK ADD CONSTRAINT [FK_접근부여_1]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[접근부여] WITH CHECK ADD CONSTRAINT [FK_접근부여_2]
    FOREIGN KEY ([채널]) REFERENCES [dbo].[채널] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[접근이력] WITH CHECK ADD CONSTRAINT [FK_접근이력_1]
    FOREIGN KEY ([대상직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[접근이력] WITH CHECK ADD CONSTRAINT [FK_접근이력_2]
    FOREIGN KEY ([처리자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[업무요청] WITH CHECK ADD CONSTRAINT [FK_업무요청_1]
    FOREIGN KEY ([요청자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[업무요청] WITH CHECK ADD CONSTRAINT [FK_업무요청_2]
    FOREIGN KEY ([담당자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[업무기록] WITH CHECK ADD CONSTRAINT [FK_업무기록_1]
    FOREIGN KEY ([업무]) REFERENCES [dbo].[업무요청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[업무기록] WITH CHECK ADD CONSTRAINT [FK_업무기록_2]
    FOREIGN KEY ([작성자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[자료판본] WITH CHECK ADD CONSTRAINT [FK_자료판본_1]
    FOREIGN KEY ([등록자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[공지확인] WITH CHECK ADD CONSTRAINT [FK_공지확인_1]
    FOREIGN KEY ([자료]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[공지확인] WITH CHECK ADD CONSTRAINT [FK_공지확인_2]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[결재요청] WITH CHECK ADD CONSTRAINT [FK_결재요청_1]
    FOREIGN KEY ([자료]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[결재요청] WITH CHECK ADD CONSTRAINT [FK_결재요청_2]
    FOREIGN KEY ([신청자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[결재단계] WITH CHECK ADD CONSTRAINT [FK_결재단계_1]
    FOREIGN KEY ([요청]) REFERENCES [dbo].[결재요청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[결재단계] WITH CHECK ADD CONSTRAINT [FK_결재단계_2]
    FOREIGN KEY ([결재자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[일정] WITH CHECK ADD CONSTRAINT [FK_일정_1]
    FOREIGN KEY ([등록자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[일정] WITH CHECK ADD CONSTRAINT [FK_일정_2]
    FOREIGN KEY ([진행자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[일정] WITH CHECK ADD CONSTRAINT [FK_일정_3]
    FOREIGN KEY ([채널]) REFERENCES [dbo].[채널] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[일정] WITH CHECK ADD CONSTRAINT [FK_일정_4]
    FOREIGN KEY ([방송]) REFERENCES [dbo].[방송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[일정] WITH CHECK ADD CONSTRAINT [FK_일정_5]
    FOREIGN KEY ([계약]) REFERENCES [dbo].[제휴계약] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[일정동기화] WITH CHECK ADD CONSTRAINT [FK_일정동기화_1]
    FOREIGN KEY ([일정]) REFERENCES [dbo].[일정] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[진행항목] WITH CHECK ADD CONSTRAINT [FK_진행항목_1]
    FOREIGN KEY ([일정]) REFERENCES [dbo].[일정] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[진행항목] WITH CHECK ADD CONSTRAINT [FK_진행항목_2]
    FOREIGN KEY ([자료]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[영상] WITH CHECK ADD CONSTRAINT [FK_영상_1]
    FOREIGN KEY ([업무]) REFERENCES [dbo].[업무요청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[영상] WITH CHECK ADD CONSTRAINT [FK_영상_2]
    FOREIGN KEY ([기획자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[영상] WITH CHECK ADD CONSTRAINT [FK_영상_3]
    FOREIGN KEY ([원본]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[영상] WITH CHECK ADD CONSTRAINT [FK_영상_4]
    FOREIGN KEY ([대본]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[편집본] WITH CHECK ADD CONSTRAINT [FK_편집본_1]
    FOREIGN KEY ([영상]) REFERENCES [dbo].[영상] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[편집본] WITH CHECK ADD CONSTRAINT [FK_편집본_2]
    FOREIGN KEY ([파일]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[편집본] WITH CHECK ADD CONSTRAINT [FK_편집본_3]
    FOREIGN KEY ([썸네일]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[편집본] WITH CHECK ADD CONSTRAINT [FK_편집본_4]
    FOREIGN KEY ([제출자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[검수요청] WITH CHECK ADD CONSTRAINT [FK_검수요청_1]
    FOREIGN KEY ([업무]) REFERENCES [dbo].[업무요청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[검수요청] WITH CHECK ADD CONSTRAINT [FK_검수요청_2]
    FOREIGN KEY ([편집본]) REFERENCES [dbo].[편집본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[검수요청] WITH CHECK ADD CONSTRAINT [FK_검수요청_3]
    FOREIGN KEY ([자료]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[검수요청] WITH CHECK ADD CONSTRAINT [FK_검수요청_4]
    FOREIGN KEY ([검토자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[수정의견] WITH CHECK ADD CONSTRAINT [FK_수정의견_1]
    FOREIGN KEY ([검수]) REFERENCES [dbo].[검수요청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[수정의견] WITH CHECK ADD CONSTRAINT [FK_수정의견_2]
    FOREIGN KEY ([반영본]) REFERENCES [dbo].[편집본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[영상게시] WITH CHECK ADD CONSTRAINT [FK_영상게시_1]
    FOREIGN KEY ([검수]) REFERENCES [dbo].[검수요청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[영상게시] WITH CHECK ADD CONSTRAINT [FK_영상게시_2]
    FOREIGN KEY ([채널]) REFERENCES [dbo].[채널] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[쇼츠구간] WITH CHECK ADD CONSTRAINT [FK_쇼츠구간_1]
    FOREIGN KEY ([영상]) REFERENCES [dbo].[영상] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[쇼츠구간] WITH CHECK ADD CONSTRAINT [FK_쇼츠구간_2]
    FOREIGN KEY ([업무]) REFERENCES [dbo].[업무요청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[지출] WITH CHECK ADD CONSTRAINT [FK_지출_1]
    FOREIGN KEY ([신청자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[지출] WITH CHECK ADD CONSTRAINT [FK_지출_2]
    FOREIGN KEY ([증빙]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[지출] WITH CHECK ADD CONSTRAINT [FK_지출_3]
    FOREIGN KEY ([예산]) REFERENCES [dbo].[제작예산] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[지출] WITH CHECK ADD CONSTRAINT [FK_지출_4]
    FOREIGN KEY ([구독]) REFERENCES [dbo].[구독] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[지출심사] WITH CHECK ADD CONSTRAINT [FK_지출심사_1]
    FOREIGN KEY ([지출]) REFERENCES [dbo].[지출] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[지출심사] WITH CHECK ADD CONSTRAINT [FK_지출심사_2]
    FOREIGN KEY ([증빙]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[지출심사] WITH CHECK ADD CONSTRAINT [FK_지출심사_3]
    FOREIGN KEY ([심사자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[지급내역] WITH CHECK ADD CONSTRAINT [FK_지급내역_1]
    FOREIGN KEY ([심사]) REFERENCES [dbo].[지출심사] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[지급내역] WITH CHECK ADD CONSTRAINT [FK_지급내역_2]
    FOREIGN KEY ([확인자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[회계연계] WITH CHECK ADD CONSTRAINT [FK_회계연계_1]
    FOREIGN KEY ([지급]) REFERENCES [dbo].[지급내역] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[제휴거래] WITH CHECK ADD CONSTRAINT [FK_제휴거래_1]
    FOREIGN KEY ([계약]) REFERENCES [dbo].[제휴계약] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[제휴거래] WITH CHECK ADD CONSTRAINT [FK_제휴거래_2]
    FOREIGN KEY ([원거래]) REFERENCES [dbo].[제휴거래] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[정산대조] WITH CHECK ADD CONSTRAINT [FK_정산대조_1]
    FOREIGN KEY ([계약]) REFERENCES [dbo].[제휴계약] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[정산대조] WITH CHECK ADD CONSTRAINT [FK_정산대조_2]
    FOREIGN KEY ([담당자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[정산대조] WITH CHECK ADD CONSTRAINT [FK_정산대조_3]
    FOREIGN KEY ([상담자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[장비이동] WITH CHECK ADD CONSTRAINT [FK_장비이동_1]
    FOREIGN KEY ([장비]) REFERENCES [dbo].[장비] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[장비이동] WITH CHECK ADD CONSTRAINT [FK_장비이동_2]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[휴가] WITH CHECK ADD CONSTRAINT [FK_휴가_1]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[휴가] WITH CHECK ADD CONSTRAINT [FK_휴가_2]
    FOREIGN KEY ([대체자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[휴가] WITH CHECK ADD CONSTRAINT [FK_휴가_3]
    FOREIGN KEY ([승인자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[연차변동] WITH CHECK ADD CONSTRAINT [FK_연차변동_1]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[연차변동] WITH CHECK ADD CONSTRAINT [FK_연차변동_2]
    FOREIGN KEY ([휴가]) REFERENCES [dbo].[휴가] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[연차변동] WITH CHECK ADD CONSTRAINT [FK_연차변동_3]
    FOREIGN KEY ([담당자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[인사점검] WITH CHECK ADD CONSTRAINT [FK_인사점검_1]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[인사점검] WITH CHECK ADD CONSTRAINT [FK_인사점검_2]
    FOREIGN KEY ([담당자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[근로계약] WITH CHECK ADD CONSTRAINT [FK_근로계약_1]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[근로계약] WITH CHECK ADD CONSTRAINT [FK_근로계약_2]
    FOREIGN KEY ([자료]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[근무기록] WITH CHECK ADD CONSTRAINT [FK_근무기록_1]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[근무기록] WITH CHECK ADD CONSTRAINT [FK_근무기록_2]
    FOREIGN KEY ([방송]) REFERENCES [dbo].[방송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[급여대조] WITH CHECK ADD CONSTRAINT [FK_급여대조_1]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[급여대조] WITH CHECK ADD CONSTRAINT [FK_급여대조_2]
    FOREIGN KEY ([명세]) REFERENCES [dbo].[자료판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[개인평가] WITH CHECK ADD CONSTRAINT [FK_개인평가_1]
    FOREIGN KEY ([직원]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[개인평가] WITH CHECK ADD CONSTRAINT [FK_개인평가_2]
    FOREIGN KEY ([평가자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[평가이의] WITH CHECK ADD CONSTRAINT [FK_평가이의_1]
    FOREIGN KEY ([평가]) REFERENCES [dbo].[개인평가] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[평가이의] WITH CHECK ADD CONSTRAINT [FK_평가이의_2]
    FOREIGN KEY ([처리자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[채널관측] WITH CHECK ADD CONSTRAINT [FK_채널관측_1]
    FOREIGN KEY ([채널]) REFERENCES [dbo].[채널] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[월목표] WITH CHECK ADD CONSTRAINT [FK_월목표_1]
    FOREIGN KEY ([채널]) REFERENCES [dbo].[채널] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[월목표] WITH CHECK ADD CONSTRAINT [FK_월목표_2]
    FOREIGN KEY ([지표]) REFERENCES [dbo].[지표정의] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[월목표] WITH CHECK ADD CONSTRAINT [FK_월목표_3]
    FOREIGN KEY ([변경자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[미달대응] WITH CHECK ADD CONSTRAINT [FK_미달대응_1]
    FOREIGN KEY ([목표]) REFERENCES [dbo].[월목표] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[미달대응] WITH CHECK ADD CONSTRAINT [FK_미달대응_2]
    FOREIGN KEY ([업무]) REFERENCES [dbo].[업무요청] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[제작예산] WITH CHECK ADD CONSTRAINT [FK_제작예산_1]
    FOREIGN KEY ([진행자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[매출전망] WITH CHECK ADD CONSTRAINT [FK_매출전망_1]
    FOREIGN KEY ([작성자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[장애] WITH CHECK ADD CONSTRAINT [FK_장애_1]
    FOREIGN KEY ([신고자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[장애] WITH CHECK ADD CONSTRAINT [FK_장애_2]
    FOREIGN KEY ([담당자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[장애] WITH CHECK ADD CONSTRAINT [FK_장애_3]
    FOREIGN KEY ([실행]) REFERENCES [dbo].[수집실행] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[장애조치] WITH CHECK ADD CONSTRAINT [FK_장애조치_1]
    FOREIGN KEY ([장애]) REFERENCES [dbo].[장애] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[장애조치] WITH CHECK ADD CONSTRAINT [FK_장애조치_2]
    FOREIGN KEY ([처리자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[복원시험] WITH CHECK ADD CONSTRAINT [FK_복원시험_1]
    FOREIGN KEY ([담당자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[보관검토] WITH CHECK ADD CONSTRAINT [FK_보관검토_1]
    FOREIGN KEY ([검토자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[변경감사] WITH CHECK ADD CONSTRAINT [FK_변경감사_1]
    FOREIGN KEY ([처리자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[민감자료접근] WITH CHECK ADD CONSTRAINT [FK_민감자료접근_1]
    FOREIGN KEY ([처리자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[민감자료접근] WITH CHECK ADD CONSTRAINT [FK_민감자료접근_2]
    FOREIGN KEY ([장애]) REFERENCES [dbo].[장애] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[발행제어] WITH CHECK ADD CONSTRAINT [FK_발행제어_1]
    FOREIGN KEY ([변경자]) REFERENCES [dbo].[직원] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[송출검토] WITH CHECK ADD CONSTRAINT [FK_송출검토_1]
    FOREIGN KEY ([방송]) REFERENCES [dbo].[방송] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[송출검토] WITH CHECK ADD CONSTRAINT [FK_송출검토_2]
    FOREIGN KEY ([지표]) REFERENCES [dbo].[지표발표] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[송출검토] WITH CHECK ADD CONSTRAINT [FK_송출검토_3]
    FOREIGN KEY ([기사]) REFERENCES [dbo].[원문판본] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[송출검토] WITH CHECK ADD CONSTRAINT [FK_송출검토_4]
    FOREIGN KEY ([심사]) REFERENCES [dbo].[문안심사] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;
ALTER TABLE [dbo].[실적집계] WITH CHECK ADD CONSTRAINT [FK_실적집계_1]
    FOREIGN KEY ([지표]) REFERENCES [dbo].[지표정의] ([ID]) ON DELETE NO ACTION ON UPDATE NO ACTION;

    COMMIT TRANSACTION;
    SELECT DB_NAME() AS [대상DB], N'생성 완료' AS [결과];
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
