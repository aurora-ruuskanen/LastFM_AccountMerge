-- sammanslagning av 2 befintliga konton på last.fm
-- Artister matchas på namn. MBID sparas om det finns, och namn utan MBID får samma rad som övriga rader med samma namn.
-- UTS är inte unikt, Last.fm innehåller dubbelregistreringar, och kan därför inte användas som unik identifierare. 

USE master;
GO

IF DB_ID('LastFM') IS NOT NULL
BEGIN
    ALTER DATABASE	LastFM SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE	LastFM;
END
GO

-- Skapa databas
CREATE DATABASE LastFM;
GO

USE LastFM;
GO

-- Skapa tabeller
CREATE TABLE Staging (
    uts         BIGINT, 
    utc_time    NVARCHAR(255), 
    artist      NVARCHAR(255),
    artist_mbid NVARCHAR(255),
    album       NVARCHAR(255),
    album_mbid  NVARCHAR(255),
    track       NVARCHAR(255),
    track_mbid  NVARCHAR(max)
);
GO

CREATE TABLE Artist (
    ArtistID    INT IDENTITY(1,1),
    ArtistName  NVARCHAR(255) NOT NULL,
    MBID        UNIQUEIDENTIFIER NULL,
    CONSTRAINT  PK_Artist   PRIMARY KEY(ArtistID)
);
GO

CREATE TABLE Album (
    AlbumID    INT IDENTITY(1,1),
    AlbumName  NVARCHAR(255) NOT NULL,
    ArtistID   INT NOT NULL,
    CONSTRAINT  PK_Album   PRIMARY KEY(AlbumID),
    CONSTRAINT  FK_Album_Artist   FOREIGN KEY(ArtistID)   REFERENCES Artist(ArtistID),
    CONSTRAINT  UQ_Album_AlbumArtist    UNIQUE(AlbumName, ArtistID)
);
GO

CREATE TABLE Track (
    TrackID    INT IDENTITY(1,1),
    TrackName  NVARCHAR(255) NOT NULL,
    ArtistID   INT NOT NULL,
    CONSTRAINT  PK_Track                PRIMARY KEY(TrackID),
    CONSTRAINT  FK_Track_Artist         FOREIGN KEY(ArtistID)   REFERENCES Artist(ArtistID),
    CONSTRAINT  UQ_Track_TrackArtist    UNIQUE(TrackName, ArtistID)
);
GO

CREATE TABLE Plays (
    PlayID      INT IDENTITY(1,1),
    UTS         BIGINT NOT NULL,
    TimePlayed  DATETIME2 NOT NULL,
    TrackID     INT NOT NULL,
    AlbumID     INT NULL,
    CONSTRAINT  PK_Plays        PRIMARY KEY(PlayID),
    CONSTRAINT  FK_Plays_Track  FOREIGN KEY(TrackID)   REFERENCES Track(TrackID),
    CONSTRAINT  FK_Plays_Album  FOREIGN KEY(AlbumID)   REFERENCES Album(AlbumID)
);
GO

-- Skapa index
CREATE UNIQUE INDEX UX_Artist_MBID
ON Artist (MBID)
WHERE MBID IS NOT NULL
;
GO

-- Täcker MIN/MAX(TimePlayed) per låt utan sortering av hela Plays
CREATE INDEX IX_Plays_TrackID_TimePlayed
ON Plays (TrackID, TimePlayed)
;
GO

-- Importera rådata
-- Import av gammalt konto 1. Hämta din egen data på: https://lastfm.ghan.nl/export/
BULK INSERT Staging
FROM 'Din sökväg här'
WITH (
    FORMAT = 'CSV',
    FIELDQUOTE = '"',
    FIRSTROW = 2,
    FIELDTERMINATOR = ',',
    CODEPAGE = '65001'
);
GO

-- Import av aktuellt konto nr 2.
BULK INSERT Staging
FROM 'Din sökväg här'
WITH (
    FORMAT = 'CSV',
    FIELDQUOTE = '"',
    FIRSTROW = 2,
    FIELDTERMINATOR = ',',
    CODEPAGE = '65001'
);
GO

-- Korrigera felaktig data
UPDATE Staging
    SET artist='Fyll i korrekt artist'
    WHERE artist='Fyll i felaktig artist'

UPDATE Staging
    SET artist='Fyll i korrekt artist'
    WHERE artist='Fyll i felaktig artist 1' OR artist='Fyll i felaktig artist 2'

-- Fyll tabellerna med data från Staging
INSERT INTO Artist(ArtistName, MBID)
SELECT 
    artist, 
    TRY_CONVERT(UNIQUEIDENTIFIER, MAX(artist_mbid))
FROM Staging
GROUP BY artist;

INSERT INTO Album(AlbumName,ArtistID)
SELECT
    s.album,
    a.ArtistID
FROM Staging AS s
INNER JOIN Artist AS a
    ON s.artist = a.ArtistName
WHERE s.album IS NOT NULL
GROUP BY s.album, a.ArtistID
;

INSERT INTO Track(TrackName,ArtistID)
SELECT
    s.track,
    a.ArtistID
FROM Staging AS s
INNER JOIN Artist AS a
    ON s.artist = a.ArtistName
GROUP BY s.track, a.ArtistID
;

INSERT INTO Plays(UTS,TimePlayed,TrackID,AlbumID)
SELECT
    s.uts,
    TRY_PARSE(s.utc_time AS datetime2 USING 'en-US'),
    t.TrackID,
    al.AlbumID
FROM Staging AS s
INNER JOIN Artist AS a
    ON s.artist=a.ArtistName
INNER JOIN Track AS t
    ON s.track=TrackName
    AND a.ArtistID=t.ArtistID
LEFT JOIN Album AS al
    ON s.album=al.AlbumName
    AND a.ArtistID=al.ArtistID
;
GO

/* -- Frågor jag vill ha besvarade

-- Mina mest spelade artister
SELECT
    a.ArtistName,
    COUNT(*) AS [Number of plays]
FROM Plays AS p
INNER JOIN Track AS t
    ON p.TrackID=t.TrackID
INNER JOIN Artist AS a
    ON t.ArtistID=a.ArtistID
GROUP BY a.ArtistName
ORDER BY [Number of plays] DESC
;

-- Mina mest spelade album
SELECT
    al.AlbumName AS [Album Name],
    a.ArtistName AS [Artist Name],
    COUNT(*) AS [Number of plays]
FROM Plays AS p
INNER JOIN Album AS al
    ON p.AlbumID=al.AlbumID
INNER JOIN Artist AS a
    ON al.ArtistID=a.ArtistID
GROUP BY al.AlbumName, a.ArtistName
ORDER BY [Number of plays] DESC
;

-- Mina mest spelade låtar
SELECT
    t.TrackName AS [Track Name],
    a.ArtistName AS [Artist Name],
    COUNT(*) AS [Number of plays]
FROM Plays AS p
INNER JOIN Track AS t
    ON p.TrackID=t.TrackID
INNER JOIN Artist AS a
    ON t.ArtistID=a.ArtistID
GROUP BY t.TrackName, a.ArtistName
ORDER BY [Number of plays] DESC
;

-- Första lyssnade låt
SELECT
    t.TrackName AS [Track Name],
    a.ArtistName AS [Artist Name],
    MIN(p.TimePlayed) AS [First Played]
FROM Track AS t
INNER JOIN Plays AS p
    ON t.TrackID=p.TrackID
INNER JOIN Artist AS a
    ON t.ArtistID=a.ArtistID
GROUP BY t.TrackID, t.TrackName, a.ArtistName
ORDER BY [First Played]
;

-- Senast lyssnade låt
SELECT
    t.TrackName AS [Track Name],
    a.ArtistName AS [Artist Name],
    MAX(p.TimePlayed) AS [Last Played]
FROM Track AS t
INNER JOIN Plays AS p
    ON t.TrackID=p.TrackID
INNER JOIN Artist AS a
    ON t.ArtistID=a.ArtistID
GROUP BY t.TrackID, t.TrackName, a.ArtistName
ORDER BY [Last Played] DESC
;

-- Totalt antal lyssningar
SELECT COUNT(*) AS [Total plays]
FROM Plays
;

-- Totalt antal lyssnade unika artister
SELECT COUNT(*) AS [Total artists]
FROM Artist
;

-- Spelat denna dag för 20 år sedan
SELECT 
    t.TrackName AS [Track Name],
    a.ArtistName AS [Artist Name]
FROM Track AS t
INNER JOIN Plays AS p
    ON t.TrackID=p.TrackID
INNER JOIN Artist AS a
    ON t.ArtistID=a.ArtistID
WHERE CAST(p.TimePlayed AS DATE) = CAST(DATEADD(YEAR,-20,GETUTCDATE()) AS DATE)
;

-- Slumpmässig låt det var mer än 5 år sedan jag lyssnade på sist
SELECT TOP 1
    t.TrackName AS [Track Name],
    a.ArtistName AS [Artist Name],
    MAX(p.TimePlayed) AS [Last Played]
FROM Track AS t
INNER JOIN Plays AS p
    ON t.TrackID=p.TrackID
INNER JOIN Artist AS a
    ON t.ArtistID=a.ArtistID
GROUP BY t.TrackName, a.ArtistName
HAVING MAX(p.TimePlayed) < DATEADD(YEAR,-5,GETUTCDATE())
ORDER BY NEWID()
;
GO

-- Mest lyssnade artist per år
CREATE OR ALTER VIEW vw_ListensPerYear AS
SELECT
    YEAR(p.TimePlayed) AS [Year],
    a.ArtistName,
    COUNT(*) AS [Number of plays],
    RANK () OVER (PARTITION BY YEAR(p.TimePlayed) ORDER BY COUNT(*) DESC) AS [Artist Rank]
FROM Plays AS p
INNER JOIN Track AS t
    ON p.TrackID=t.TrackID
INNER JOIN Artist AS a
    ON t.ArtistID=a.ArtistID
GROUP BY YEAR(p.TimePlayed), a.ArtistName
;
GO

SELECT 
    [Year],
    ArtistName,
    [Number of Plays],
    [Artist Rank]
FROM dbo.vw_ListensPerYear
WHERE [Artist Rank]<=3
ORDER BY [Year];
*/

