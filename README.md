# Platforma za privatne casove

Projekat iz predmeta Razvoj multiplatformskih aplikacija

## Članovi tima

| Ime i prezime | Broj indeksa | GitHub |
|---|---|---|
| Dimitrije Stepanovic | 97/24 SI | dxmv |
| Ilija Pavlovic | 66/24 SI | bgilija |

## Opis sistema

Platforma povezuje profesore i nastavnike koji drže privatne časove sa učenicima i studentima kojima treba pomoć iz nekog predmeta ili priprema za prijemni ispit. Profesor objavljuje oglase. Svaki oglas pokriva jedan predmet ili oblast i ima opis, nivo i cenu časa, a u okviru njega profesor nudi slobodne termine. Jedan profesor može imati više oglasa, a termini iz svih njegovih oglasa dele isti kalendar.

Učenik pregleda profil profesora (osnovni podaci, obrazovanje, radno iskustvo, oglasi sa cenama i recenzije), bira termin i šalje zahtev za čas uz kratku poruku o tome šta mu je potrebno. Posle održanog časa učenik može da ostavi recenziju. Administrator proverava podatke koje profesor navodi, diplomu i LinkedIn profil, i profesoru čiji su podaci potvrđeni dodeljuje oznaku verifikovanog profesora.

Glavni pojam sistema je čas; zahtev učenika, beleška sa časa i recenzija vezuju se za njegov zapis.

## Ispunjenost zahteva

**1. Uloge.** Sistem ima četiri uloge sa različitim ovlašćenjima: posetilac (pregleda javne profile i oglase), učenik (zakazuje časove i ostavlja recenzije), profesor (objavljuje oglase i termine, potvrđuje zahteve i beleži održane časove) i administrator (verifikuje profesore i moderiše recenzije).

**2. Stanja.** Čas prolazi kroz stanja: na čekanju, potvrđen, održan i otkazan, uz sporedna stanja odbijen i neodržan (učenik se nije pojavio). Profil profesora ima zaseban tok verifikacije: neverifikovan, na proveri, verifikovan ili odbijen.

**3. Pravila.** Učenik može imati najviše tri zahteva na čekanju, čas se otkazuje najkasnije 24 sata pre početka, a recenziju može ostaviti samo učenik čiji je čas kod tog profesora označen kao održan, i to jednu po času. O terminu odlučuje server: više učenika može zatražiti isti termin, ali kada profesor potvrdi jedan zahtev, ostali se automatski odbijaju, a ako učenik povuče zahtev u istom trenutku kada ga profesor potvrđuje, server odlučuje koja izmena važi.

**4. Rad bez mreže.** Profesor koji drži čas uživo, kod učenika ili u čitaonici, na kraju časa i bez mreže označava čas kao održan i upisuje kratku belešku o pređenom gradivu, a izmene se šalju serveru po povratku mreže. Učeniku je za izmene potrebna mreža, jer o terminu odlučuje server. Detalji su u odeljku [Rad bez mreže](#rad-bez-mreže).

**5. Posao za osoblje.** Administrator radi sa redom zahteva za verifikaciju, u kome uporedo pregleda priloženu diplomu, LinkedIn profil i podatke koje je profesor uneo. Radi i sa pregledom svih profesora, oglasa i prijavljenih recenzija za moderaciju, što zahteva veći ekran.

**6. Javni sadržaj.** Bez prijave su dostupni profili profesora i stranice oglasa sa opisom, cenom i recenzijama, kao i pregled oglasa po predmetu i gradu. Stranica oglasa, na primer „matematika za prijemni, Beograd", upravo je ono što ljudi traže preko pretraživača kada im treba profesor.

## Server

Server je Dart aplikacija na Relic-u u `apps/server`, nad PostgreSQL bazom. Šema se pravi iz migracija u `apps/server/migrations` (dbmate), a pri prvom pokretanju nad praznom bazom server upisuje demo podatke. Lozinke se čuvaju samo kao Argon2id heš.

- **Ista pravila.** Pre svakog upisa server izvršava isti kod iz paketa `domain` i `use_cases` kao i aplikacije. Da termin ima najviše jedan potvrđen čas, i koja izmena važi kada se povlačenje zahteva i potvrda dese u istom trenutku, odlučuje baza: jedinstveni indeks i uslovni UPDATE.
- **Ugovor.** Paket `api_contract` sadrži oblik poruka i kodove grešaka, `api_mapping` prevodi domen u poruke i nazad, a `api_client` je zajednički klijent obe aplikacije. Greška stiže kao kod sa podacima, a tekst poruke sastavlja aplikacija.
- **Prijava.** Sesija je JWT token. U pregledaču se čuva u HttpOnly kolačiću, a na telefonu i desktopu u sigurnom skladištu iza `TokenStore` porta. Ističe posle `SESSION_TTL_MINUTES` minuta. Uloge i vlasništvo proverava `AccessPolicy` iz paketa `domain`, i na serveru i u obe aplikacije; tuđ čas server vraća kao 404.
- **Spoljni servis.** Email preko Resend-a, iza `Mailer` porta, poziva samo server. Šalje se kada učenik zatraži čas i kada profesor zahtev potvrdi (tada i učenicima čiji su zahtevi automatski odbijeni) ili odbije. Bez ključa (`RESEND_API_KEY` prazan) server email samo upisuje u svoj log. Sa ključem sav email ide na `MAIL_TO`, jer Resend-ov probni pošiljalac isporučuje samo na adresu sa kojom je nalog otvoren.
- **Tačno jednom.** Ishod časa (`held`, `no-show`, `rejection`) server prima uz zaglavlje `Idempotency-Key` i vreme izmene u telu (`recordedAt`), pa izmena poslata više puta ima jedan efekat. Pravila su u odeljku [Pravila ponavljanja, sukoba i odbijanja](#pravila-ponavljanja-sukoba-i-odbijanja).

## Rad bez mreže

Bez mreže radi **backoffice na desktopu** (Windows i macOS). Mobilna aplikacija i backoffice u pregledaču rade samo uz mrežu.

### Zašto backoffice na desktopu

**Čiji posao staje.** Profesorov. Profesor drži časove uživo, u stanu učenika, u čitaonici ili u školi, a tamo često nema Wi-Fi-ja ili je mobilni signal slab. Backoffice je jedina aplikacija koju profesor koristi: u njemu vidi ko mu sledeći dolazi, i u njemu na kraju časa beleži šta je urađeno. Kad backoffice bez mreže ne bi radio, profesor ne bi znao šta je učenik tražio, a belešku bi pisao kasnije, po sećanju.

**Koliko dugo.** Obično jedan do tri sata, koliko traju jedan ili dva časa van kuće. Ponekad ceo dan, kad profesor drži više časova zaredom na različitim mestima.

**Šta tada mora da vidi.** Svoje časove: ko dolazi, kada, koliko čas traje i šta je učenik napisao u zahtevu. To su ekran „Časovi“ i detalj časa.

**Šta tada mora da uradi.** Na kraju časa da ga označi kao održan i upiše belešku o pređenom gradivu, ili da ga označi kao neodržan kad učenik nije došao. Između dva časa da odbije zahtev koji ne može da primi.

**Koliko uređaja menja iste podatke.** Tri: profesorov laptop, koji nosi na časove, njegov računar kod kuće i telefon učenika, sa kog učenik povlači zahtev ili otkazuje čas. Zato sukob nije samo teorija: profesor kod kuće može da označi čas koji je već označio na laptopu bez mreže, a učenik može da povuče zahtev koji je profesor u međuvremenu odbio.

**Zašto ne mobilna aplikacija.** Glavni posao učenika je da zatraži termin, a da li je termin još slobodan zna samo server, jer isti termin traži više učenika. Zahtev sačuvan na telefonu bez mreže ne bi učeniku ništa obećao, jer bi termin u međuvremenu mogao da dobije neko drugi. Čas se otkazuje najkasnije 24 sata pre početka, pa ništa ne mora da se uradi baš u trenutku kad signala nema: učenik sačeka mrežu, a recenziju napiše kasnije. Kod profesora je obrnuto: beleška nastaje na kraju časa, na mestu gde je čas održan, i ne može da čeka.

### Šta radi bez mreže, a šta namerno samo uz mrežu

- **Ekrani bez mreže:** „Časovi“, sa sva četiri taba (Na čekanju, Potvrđeni, Održani, Arhiva), i detalj časa. Čitaju samo iz lokalne baze. Odgovor servera se prvo upiše u bazu, a ekran promenu dobija iz baze, kroz tok (`LessonFeed.watch` u `apps/backoffice/lib/data/local_first_lessons.dart`).
- **Izmene bez mreže:** „Označi kao održan“ (uz belešku), „Označi kao neodržan“ i „Odbij“. Izmena se u istoj transakciji upiše u lokalnu bazu i u red izmena, pa je odmah na ekranu, uz oznaku „Čeka slanje“. U detalju piše *Sačuvano na ovom računaru. Šalje se serveru čim se veza vrati.*
- **Samo uz mrežu, namerno:**
  - „Potvrdi“: o terminu odlučuje server, jer isti termin traži više učenika. Dok osvežavanje ne uspeva, ispod dugmeta piše *Potvrda traži vezu: o terminu odlučuje server.* Pokušaj bez veze javlja *Nema veze sa serverom. Izmena nije sačuvana.*
  - Prijava: lozinku proverava samo server.
  - „Verifikacija“: administrator radi u kancelariji i treba mu sveže stanje dokumenata. Bez veze piše *Red za verifikaciju nije učitan.*, uz dugme „Pokušaj ponovo“.
- **Stanje veze.** Pored dugmeta Osveži uvek piše koliko je lista stara: *Osveženo 14:05*. Kad osvežavanje ne uspe, poslednji podaci ostaju na ekranu, a piše *Nema veze sa serverom · poslednje osvežavanje 14:05* ili *Greška na serveru · poslednje osvežavanje 14:05*. Kad poslednje osvežavanje nije bilo danas, piše i datum.
- **Šta se čuva na računaru.** SQLite baza preko paketa drift (`apps/backoffice/lib/data/local/local_database.dart`), sa tri tabele: prijavljeni korisnik, časovi i red izmena. Čuvaju se svi časovi prijavljenog profesora, i prošli i budući, kao JSON iz ugovora (`LessonDto`), po jedan red za čas. Ne samo današnji, jer profesor gleda i sledeću nedelju, a lista jednog profesora je mala.
- **Pokretanje bez mreže.** Aplikacija se otvara sa poslednjim prijavljenim korisnikom i njegovim poslednjim podacima (`local_first_sessions.dart`).
- **Odjava.** Brišu se časovi i prijavljeni korisnik, a red izmena ostaje. Kada nešto čeka slanje ili nema veze, aplikacija prvo pita, na primer: *Neposlate izmene: 2. Ostaju na ovom računaru i šalju se kad se ponovo prijaviš. Ne šalju se u ime drugog korisnika. Bez veze sa serverom niko ne može da se prijavi.* Ko se zatim prijavi vidi samo svoje časove. Tuđe izmene ostaju u redu i ne šalju se, jer se pre svakog slanja proverava ko je prijavljen.
- **Istekla prijava.** Kao odjava: časovi se brišu, red ostaje, a ekran za prijavu kaže *Prijava je istekla. Prijavi se ponovo.* Kad se isti profesor ponovo prijavi, red se šalje.
- **Pregledač.** Backoffice u pregledaču nema lokalnu bazu (`apps/backoffice/lib/server_dependencies_web.dart`), pa radi samo uz mrežu. Kad veze nema, to piše u liniji stanja veze, a izmena javlja *Nema veze sa serverom. Izmena nije sačuvana.*

## Pravila ponavljanja, sukoba i odbijanja

### Ponavljanje

Kôd: `sendAgain` i `syncEvery` u `packages/use_cases/lib/src/lessons/send_rule.dart`. Red šalje `LocalFirstLessons` u `apps/backoffice/lib/data/local_first_lessons.dart`.

- **Kada red šalje.** Kad se otvori ekran „Časovi“ (pa i pri pokretanju aplikacije), odmah posle svake izmene, na dugme Osveži i na svakih 15 sekundi. Korisnik ne mora ništa da pritisne. Svako osvežavanje prvo pošalje red, pa preuzme listu.
- **Redom.** Izmene se šalju od najstarije. Pre svake se proverava da je prijavljen isti korisnik koji je izmenu napravio.
- **Šta se šalje ponovo.** Izmena ostaje u redu kada server ne odgovori (nema veze ili je server zaustavljen), kada vrati grešku 5xx, kada podaci nisu dostupni iz drugog razloga, i kada je prijava istekla (tada posle ponovne prijave istog korisnika). Na prvoj takvoj grešci slanje staje do sledećeg osvežavanja, za najviše 15 sekundi, i sve izmene ostaju u redu. Broj pokušaja nije ograničen.
- **Kada staje.** Kada server izmenu prihvati, ona izlazi iz reda. Kada je odbije, izlazi iz reda kao odbijena (vidi [Odbijanje](#odbijanje)).
- **Ključ.** Kada se izmena upiše u red, dobija nasumičan ključ od 32 heksadecimalne cifre, a red ga šalje u zaglavlju `Idempotency-Key` pri svakom pokušaju. Ključ nastaje pri upisu, a ne pri slanju: inače bi svaki pokušaj imao nov ključ i server ne bi prepoznao ponovljen zahtev.
- **Server i ključ** (`apps/server/lib/src/idempotency.dart`). Za istog korisnika, isti ključ i isti zahtev (putanja i telo) server vraća sačuvan odgovor, uz zaglavlje `Idempotent-Replayed: true`, i ne pravi novi efekat. Isti ključ uz drugi zahtev odbija sa `422 idempotency-key-reused`. Odgovori 5xx se ne čuvaju, jer je greška servera prolazna. Ključ se pamti 7 dana; posle toga ponovljenu izmenu i dalje prepoznaje pravilo iste namere.
- **Čije vreme važi.** Vreme na računaru kada je dugme pritisnuto, poslato kao `recordedAt`, ali nikad posle vremena servera (`actionTime` u paketu `domain`). Čas označen kao održan u 18 h, a poslat u 22 h, na serveru je održan u 18 h. Za to vreme se proverava i da je čas počeo.

### Sukob

Kôd: `sameIntent` u `packages/domain/lib/src/lesson/lesson_status.dart`, a primenjuje ga `_change` u `apps/server/lib/src/staff_handlers.dart`. Serverski testovi za sukob i istu nameru su u `apps/server/test/idempotency_test.dart`.

- **Važi izmena koja prva stigne na server.** O ishodu odlučuje server, jer jedini vidi izmene sa svih uređaja. Druga izmena istog časa se odbija sa `409 invalid-transition`, uz stanje koje važi.
- **Sukob** su izmene koje se isključuju: jedan računar označi čas kao održan, a drugi kao neodržan; dve različite beleške za isti čas, da nijedna ne nestane bez traga; profesor odbije zahtev koji je učenik u međuvremenu povukao; profesor odbije zahtev koji je na drugom računaru već potvrđen.
- **Ista namera nije sukob.** Oba uređaja zabeleže isti ishod: održan pa održan, kad druga izmena ima istu belešku ili je nema; neodržan pa neodržan; odbijen pa odbijen. Server vraća `200` i čas kakav jeste, bez drugog upisa i bez drugog mejla.
- **Odbačeno.** „Poslednja izmena važi“: učenik je posle „održan“ možda već napisao recenziju, a kasniji „neodržan“ bi je ostavio bez održanog časa. „Korisnik bira“: profesor bi morao da bira između svoje izmene i izmene sa drugog uređaja koju nije video, a učenik ne bi znao šta važi dok profesor ne odluči.

### Odbijanje

- **Odbijena izmena izlazi iz reda i više se ne šalje.** U istom osvežavanju čas na ekranu dobija stanje sa servera, pa posle sinhronizacije svi uređaji prikazuju isto.
- **Gde profesor to vidi.** Iznad tabova, u svakom tabu, i posle gašenja aplikacije, dok ne pritisne „U redu“, jer razlog ostaje u lokalnoj bazi. Na primer: *Server nije prihvatio izmenu „Neodržan“ (Luka Ilić, 21. dec 13:00). Čas je u međuvremenu označen kao održan. Prikazano je stanje sa servera.* Ako je odbijena izmena imala belešku, poruka je navodi (*Tvoja beleška: „…“*), da tekst ne propadne.
- **Šta može dalje.** Čas je u stanju sa servera, pa profesor radi ono što to stanje dozvoljava, a belešku iz poruke može da prepiše ili sačuva.
- **Koje greške korisnik vidi.** Nema veze, greška servera i istekla prijava ne prekidaju rad: izmena čeka u redu, a ekran pokazuje „Čeka slanje“ i stanje veze. Korisnik vidi odbijanje servera, sa razlogom, i izmene koje bez veze ne mogu ni da se sačuvaju. „Nema veze sa serverom“ i „Server nije prihvatio izmenu“ su različite poruke, bez tehničkog teksta.

## Plugin: dodaj čas u kalendar

Na detalju potvrđenog časa u mobilnoj aplikaciji učenik dodirne „Dodaj u kalendar“, a telefon otvori svoj kalendar sa već popunjenim časom: naslov je „Čas: ime profesora“, opis je poruka koju je učenik poslao, a početak i kraj su termin časa. Događaj čuva sam učenik. Flutter ne ume da otvori kalendar telefona, pa je to sopstveni plugin `plugins/lesson_calendar` sa nativnim kodom u Kotlinu, samo za Android.

- **Veza Darta i Kotlina.** Opisana je na jednom mestu, u `plugins/lesson_calendar/pigeons/calendar_api.dart` (Pigeon). Iz tog fajla se generišu `lib/src/calendar_api.g.dart` i `CalendarApi.g.kt`, i oba su u repozitorijumu. Posle izmene opisa, u folderu plugina: `dart run pigeon --input pigeons/calendar_api.dart`.
- **Nativni kôd.** `LessonCalendarPlugin.kt` šalje Android Intent `ACTION_INSERT` sa naslovom, opisom i vremenom. Kada na telefonu nema aplikacije za kalendar, vraća `false`.
- **Port i adapter.** Ekran zna samo za port `LessonCalendar` iz paketa `use_cases`. Adapter `PhoneCalendar` (`apps/mobile/lib/data`) od časa pravi događaj i poziva plugin. U testovima ekran dobija lažni kalendar.
- **Dozvola.** Nije potrebna, jer aplikacija ne upisuje ništa u kalendar, nego samo otvara kalendar telefona. Zato aplikacija i ne zna da li je događaj sačuvan, već samo da se kalendar otvorio.
- **Bez plugina.** Na platformi bez nativnog dela (veb, iOS) i na telefonu bez kalendara aplikacija radi dalje, a posle dodira na dugme piše *Kalendar nije dostupan na ovom uređaju.*

Provera na Androidu: prijava kao `ucenik1`, potvrđen čas, „Dodaj u kalendar“. Na emulatoru Google Calendar popunjen čas prikazuje tek kada je na emulatoru prijavljen Google nalog, a bez naloga otvara samo mesečni prikaz. Provera na platformi bez implementacije, nad demo podacima:

    cd apps/mobile
    flutter run -d chrome --web-port 8083 --dart-define=FAKE_DATA=true

pa isti čas i isto dugme.

## Pokretanje

Potrebni su Docker (sa Compose-om) i Flutter (stable).

**1. Server i baza.** Iz korena repozitorijuma, jednom:

    cp .env.example .env

Zatim jednom komandom baza, migracije i server:

    docker compose up -d

Provera: `docker compose ps -a` (servis `migrate` je završio sa `Exited (0)`, a `db` i `server` rade) i

    curl localhost:8080/health

koji vraća `ok`.

Ispočetka, sa svežim demo podacima (`--build` ponovo pravi server, ako se njegov kôd promenio):

    docker compose down -v
    docker compose up -d --build

Vremena časova u demo podacima računaju se od trenutka upisa, pa bazu treba osvežiti pred demo. **Posle svakog `down -v` obriši i lokalnu bazu backoffice-a na desktopu**, inače stari red izmena ode na nov server:

- macOS: `rm ~/Library/Containers/rs.raf.tim14.backoffice/Data/Library/Application\ Support/rs.raf.tim14.backoffice/casovi-*`
- Windows (PowerShell): `Remove-Item "$env:APPDATA\rs.raf.tim14\backoffice\casovi-*"`

Pregled baze u Adminer-u, po potrebi: `docker compose --profile tools up -d adminer`, pa http://localhost:8082.

**2. Aplikacije.** Zavisnosti se preuzimaju jednom, iz korena repozitorijuma:

    flutter pub get

Mobilna aplikacija (Android emulator, koji server vidi na `10.0.2.2:8080`):

    cd apps/mobile
    flutter run

Na pravom telefonu treba dodati adresu računara, na primer `--dart-define=SERVER_URL=http://192.168.1.10:8080`.

Backoffice na desktopu, onaj koji radi bez mreže:

    cd apps/backoffice
    flutter run -d windows

ili `flutter run -d macos`. Za Windows je potreban Visual Studio 2022 sa „Desktop development with C++“, a za `-d macos` Xcode.

Backoffice u pregledaču (port 8081 je adresa dozvoljena u `CORS_ORIGINS`):

    cd apps/backoffice
    flutter run -d chrome --web-port 8081

Obe aplikacije mogu da se pokrenu i bez servera, nad demo podacima iz KT1: `--dart-define=FAKE_DATA=true`.

## Demo nalozi

Lozinka svih naloga je `DEMO_PASSWORD` iz `.env` (`casovi-demo` u `.env.example`).

| Prijava | Korisnik | Uloga | Aplikacija |
|---|---|---|---|
| `ucenik1` | Ana Marković | učenik | mobilna |
| `ucenik2` | Nikola Petrović | učenik | mobilna |
| `profesor1` | Milica Jovanović | profesor | backoffice |
| `admin1` | Jovana Ilić | administrator | backoffice |

## Provera rada bez mreže

**Priprema.** Server ispočetka i obrisana lokalna baza backoffice-a (vidi [Pokretanje](#pokretanje)), pa backoffice na desktopu i prijava kao `profesor1`.

- **Mreža se prekida zaustavljanjem servera:** `docker compose stop server`, a vraća se sa `docker compose start server`. Server je na istom računaru, pa gašenje Wi-Fi-ja ne prekida vezu desktop aplikacije sa njim.
- **Prozor aplikacije neka bude vidljiv:** Flutter ne iscrtava prozor koji je potpuno pokriven drugim.
- **Svaka provera ima svoj čas,** jer se ishod časa upisuje samo jednom. Časovi za „održan“ i „neodržan“ su u tabu Potvrđeni i već su počeli, u koje god doba dana da je baza napravljena. Zahtevi za „Odbij“ su u tabu Na čekanju. Za ponovnu probu: priprema ispočetka.

| # | Provera | Koraci | Šta se vidi |
|---|---|---|---|
| 1 | Poslednji podaci ostaju | Zaustavi server, pa Osveži | Redovi ostaju, a pored Osveži piše *Nema veze sa serverom · poslednje osvežavanje* i vreme |
| 2 | Pokretanje bez mreže | Server stoji. Ugasi aplikaciju i pokreni je ponovo | I dalje si prijavljen, sa poslednjim podacima |
| 3 | Tačno jednom | Server stoji. Marija Stojanović (`c-24`): „Označi kao održan“, uz belešku. Ugasi aplikaciju. Pokreni server, pa aplikaciju | Odmah „Čeka slanje“. Posle pokretanja, bez klika i za najviše 15 sekundi, oznaka nestaje. U bazi je jedan ishod i jedan ključ (upit ispod) |
| 4 | Isti zahtev dvaput | `curl` ispod, nad `c-06` (Stefan Popović) | Isti odgovor oba puta, drugi uz `Idempotent-Replayed: true`. Isti ključ sa drugim telom: `422` |
| 5 | Dva računara | Pokreni drugi računar (ispod) i prijavi se na oba dok server radi. Zaustavi server. Računar 1: Luka Ilić (`c-25`) održan. Računar 2: isti čas neodržan. Pokreni server | Za najviše 15 sekundi oba računara prikazuju isto stanje. Računar čija je izmena stigla druga kaže da server nije prihvatio izmenu i zašto |
| 6 | Dva korisnika | Server stoji. Milica: Ana Marković (`c-01`, Na čekanju) „Odbij“, pa ugasi aplikaciju. Pokreni server. Ana u mobilnoj (`ucenik1`): isti zahtev, „Povuci zahtev“. Pokreni backoffice | *Server nije prihvatio izmenu „Odbijen“ … Učenik je u međuvremenu povukao zahtev.* Poruka ostaje i posle gašenja, dok se ne pritisne „U redu“ |
| 7 | Prekid usred slanja | `docker compose pause server`. Petar Janković (`c-26`) održan. Sačekaj 10 sekundi, pa `docker compose unpause server` | Jedan ishod i jedan ključ u bazi |
| 8 | Odjava i drugi korisnik | Server stoji. Mina Kostić (`c-27`) održan. Odjava: aplikacija pita (*Neposlate izmene: 1. …*). Pokreni server i prijavi se kao `admin1`, pa ponovo kao `profesor1` | Kao `admin1`: samo Verifikacija, bez Miličinih časova, a `c-27` je u bazi i dalje potvrđen. Kao `profesor1`: izmena stiže na server |
| 9 | Istekla prijava | U `.env` stavi `SESSION_TTL_MINUTES=1`, pa `docker compose up -d server`. Prijavi se, zaustavi server, Vuk Lazić (`c-28`) održan. Posle minuta pokreni server | Otvori se prijava: *Prijava je istekla. Prijavi se ponovo.* Posle prijave izmena stiže na server. Na kraju vrati `480` i ponovo `docker compose up -d server` |
| 10 | Pregledač | Backoffice u pregledaču, prijava kao `profesor1`. Zaustavi server. Osveži, pa „Odbij“ na zahtevu Nikole Petrovića (`c-02`) | *Nema veze sa serverom · poslednje osvežavanje* i vreme. Posle „Odbij“: *Nema veze sa serverom. Izmena nije sačuvana.* |
| 11 | Plugin | Vidi [Plugin](#plugin-dodaj-čas-u-kalendar) | Android otvara kalendar, a pregledač kaže da kalendar nije dostupan |

**Ishod i ključ u bazi** (provere 3, 5, 7, 8 i 9; na Windowsu u Git Bash-u):

    docker compose exec db psql -U casovi -c "SELECT id, status, status_at, note FROM lessons WHERE id IN ('c-24', 'c-25', 'c-26', 'c-27', 'c-28')" -c "SELECT key, status, created_at FROM idempotency_keys"

`status_at` je vreme kada je dugme pritisnuto, a ne kada je izmena stigla na server.

**Isti zahtev dvaput** (provera 4):

    TOKEN=$(curl -s localhost:8080/sessions -H 'Content-Type: application/json' \
      -d '{"login":"profesor1","password":"casovi-demo","cookie":false}' | sed 's/.*"token":"\([^"]*\)".*/\1/')
    # pokreni dvaput: isti odgovor, drugi put uz Idempotent-Replayed: true
    curl -i localhost:8080/lessons/c-06/held -H "Authorization: Bearer $TOKEN" \
      -H 'Content-Type: application/json' -H 'Idempotency-Key: proba-1' -d '{"note":"Procenti"}'
    # isti ključ, drugo telo: 422 idempotency-key-reused
    curl -i localhost:8080/lessons/c-06/held -H "Authorization: Bearer $TOKEN" \
      -H 'Content-Type: application/json' -H 'Idempotency-Key: proba-1' -d '{"note":"Razlomci"}'
    docker compose exec db psql -U casovi -c "SELECT key, status FROM idempotency_keys" -c "SELECT status, note FROM lessons WHERE id = 'c-06'"

**Dva računara na jednoj mašini** (provera 5). Aplikacija se napravi jednom i pokrene dvaput. Promenljiva `CASOVI_RACUNAR` drugom računaru daje njegovu lokalnu bazu i njegov token:

    cd apps/backoffice
    flutter build macos --debug
    APP=build/macos/Build/Products/Debug/backoffice.app/Contents/MacOS/backoffice
    $APP &
    CASOVI_RACUNAR=kuca $APP &

Na Windowsu, posle `flutter build windows --debug`, u dva PowerShell prozora:

    .\build\windows\x64\runner\Debug\backoffice.exe
    $env:CASOVI_RACUNAR='kuca'; .\build\windows\x64\runner\Debug\backoffice.exe

## Testovi

Testovi se pokreću iz foldera paketa: `dart test` u `domain`, `use_cases`, `blocs`, `api_contract`, `api_mapping` i `api_client`, a `flutter test` u `ui`, u obe aplikacije i u `plugins/lesson_calendar`. Rad bez mreže, bez servera, proveravaju testovi u `apps/backoffice/test/offline_test.dart`.

Testovi servera sa oznakom `db` traže bazu. Prvo `docker compose up -d db`, pa u `apps/server`:

    dart test

Bez baze, kao u CI-ju: `dart test -x db`.

