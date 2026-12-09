# Last.fm-databas

Ett inlärningsprojekt i SQL Server där jag slår ihop exporterad lyssningsdata från två Last.fm-konton till en normaliserad databas.

## Syfte

- Samla all min lyssningshistorik på ett ställe.
- Öva på SQL: datamodellering, import (ETL), `JOIN`, `GROUP BY` och datakvalitet.

## Datakälla

- Två CSV-exporter från Last.fm, en per konto, via tjänsten: https://lastfm.ghan.nl/export/
- Kolumner: `uts`, `utc_time`, `artist`, `artist_mbid`, `album`, `album_mbid`, `track`, `track_mbid`.
- Kontona överlappar inte i tid: det äldre kontot användes inte efter att jag skaffade det nya.
- Totalt **94 851 lyssningar**.

## Datamodell

```
Artist (ArtistID, ArtistName, MBID)
Album  (AlbumID, AlbumName, ArtistID)
Track  (TrackID, TrackName, ArtistID)
Plays  (PlayID, UTS, TimePlayed, TrackID, AlbumID)
```

| Tabell | Antal rader |
|---|---|
| Artist| 3583 |
| Album | 8 489 |
| Track | 25 882 |
| Plays | 94 851 |

- `Plays.AlbumID` är nullable, eftersom många lyssningar saknar album.
- `Plays` har inget `ArtistID`: artisten nås via `Track`, så informationen lagras bara på ett ställe.
- `Artist.MBID` har ett filtrerat unikt index (`WHERE MBID IS NOT NULL`), många artister kan sakna MBID men inget MBID förekommer två gånger.

## Hur importen går till

1. Båda CSV-filerna läses in i `Staging` med `BULK INSERT`. Alla kolumner är text förutom uts som är BIGINT, eftersom staging inte ska tolka något.
2. `Artist` fylls med en rad per artistnamn (`GROUP BY artist`), med MBID om något av artistens rader har ett.
3. `Album` fylls med unika kombinationer av album och artist. Lyssningar utan album hoppas över.
4. `Track` fylls med unika kombinationer av låt och artist.
5. `Plays` fylls med alla lyssningar. `TrackID` och `AlbumID` slås upp med `JOIN` (album med `LEFT JOIN`), och `utc_time` görs om till `DATETIME2` med `TRY_PARSE(... USING 'en-US')`.

Efter varje steg kontrollerades radantalet mot förväntat antal.

## Designval och avgränsningar

- **Identitet för låt och album är namn plus artist.** Olika utgåvor och versioner (remasters, deluxe-album, liveversioner) slås ihop, eftersom jag inte bryr mig om skillnaden i denna kontext. Därför har `Track` och `Album` unika constraints på (namn, `ArtistID`) och lagrar inget MBID.
- **Artister matchas på namn.** Jag kontrollerade att ett MBID aldrig har mer än ett artistnamn, så namnet fungerar som koppling. MBID sparas i `Artist` men används inte som nyckel.
- **En artist per album.** Last.fm-exporten ger en artist per lyssning, så albumets artist är den artist som angavs. Därför finns ingen `AlbumArtist`-tabell. Samlingsalbum kan därför bli flera albumrader. Det går att bygga ut senare.
- **`UTS` är inte unikt.** Last.fm innehåller dubbelregistreringar, där samma artist registrerats två gånger samma sekund. Jag kan inte avgöra vilken som är korrekt, så båda behålls och `PlayID` är primärnyckel.
- **`TimePlayed` och `UTS` lagras båda.** De beskriver samma tidpunkt. Det är en medveten redundans i denna övning.
- **Ingen kontokolumn.** Vilket konto en lyssning kom från sparas inte i `Plays` eftersom det inte finns något överlapp mellan kontona, det går att avgöra vilket konto en lyssning kommer ifrån genom att titta på tidsstämpeln. 

## Kända brister

- Stavningsvarianter av låt-, album- och artistnamn är inte städade ännu, så samma sak kan finnas som flera rader.
- Teckenkodning: vissa namn kan var dubbelkodade i källfilen (till exempel `â€™` i stället för `’`). Dessa är inte rättade.
- Raka (`'`) och böjda (`’`) apostrofer räknas som olika tecken, vilket kan ge falska dubbletter.

## Krav

- SQL Server 2017 eller senare (`BULK INSERT` med `FORMAT = 'CSV'` kräver det).
- Behörighet att skapa och ta bort databaser, samt `ADMINISTER BULK OPERATIONS`.
- CSV-filerna måste ligga på en plats som SQL Server kan läsa. Sökvägen gäller
  servern, inte nödvändigtvis din dator. Kör du SQL Server i Docker eller på en
  annan maskin måste filerna ligga där.
- Egna exporter från Last.fm, eftersom CSV-filerna inte ingår i projektet.

## Köra projektet

1. Använd filen LastFM-upload1.sql
2. Ändra sökvägarna till CSV-filerna i `BULK INSERT`-satserna.
3. Kör skriptet i SQL Server Management Studio. Det kör följande i ordning:
   - tar bort databasen `LastFM` om den finns, och skapar den på nytt
   - skapar tabeller och index
   - läser in båda CSV-filerna till `Staging`
   - fyller `Artist`, `Album`, `Track` och `Plays`
4. Kontrollera radantalen mot tabellen ovan.

**Varning:** skriptet raderar en befintlig databas som heter `LastFM` och
skapar den på nytt. Har du en annan databas med det namnet, byt namn i
skriptet först. Skriptet går att köra om, men all data i databasen återskapas
då från CSV-filerna.

## Exempelfrågor som finns med i filen:

- Vad lyssnade jag på denna dag för xx år sedan?
- Mest lyssnade artister, album, låtar
- Första och senaste lyssnade låt
- Antal lyssnade artister
- Antal lyssningar
- Mest lyssnade artist per år

## Lärdomar

- `FORMAT = 'CSV'` i `BULK INSERT` hanterar radslut själv. En explicit `ROWTERMINATOR` orsakade fel.
- Ett unikt index i SQL Server tillåter bara en `NULL`. Ett filtrerat index löser det.
- `GROUP BY` kräver att allt i `SELECT` antingen grupperas eller aggregeras.
- `LEFT JOIN` behövs för att behålla rader utan matchning (lyssningar utan album).
