----------------------------------------------------------------------------------
-- Naziv projekta: Digitalni sat na Spartan FPGA platformi
-- Opis: Prikaz digitalnog sata u formatu HH:MM:SS na LCD displeju
-- LCD: HD44780 kompatibilan LCD u 4-bitnom rezimu rada
-- Takt: 50 MHz
-- Jezik: VHDL
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

----------------------------------------------------------------------------------
-- ENTITET
-- Ovaj deo definise ulazne i izlazne signale glavnog FPGA modula.
----------------------------------------------------------------------------------

entity digitalni_sat_lcd is
    Port (
        clk     : in  std_logic;                         -- Ulazni takt FPGA ploce, pretpostavljeno 50 MHz
        reset   : in  std_logic;                         -- Reset signal, aktivan na logicku jedinicu

        LCD_D   : out std_logic_vector(3 downto 0);      -- Cetvorobitna data magistrala ka LCD displeju
        LCD_E   : out std_logic;                         -- Enable signal LCD displeja
        LCD_RS  : out std_logic;                         -- Register Select: 0 = komanda, 1 = podatak
        LCD_RW  : out std_logic;                         -- Read/Write: 0 = upis, 1 = citanje

        LED     : out std_logic_vector(7 downto 0)       -- LED izlazi za dijagnostiku
    );
end digitalni_sat_lcd;

----------------------------------------------------------------------------------
-- ARHITEKTURA
----------------------------------------------------------------------------------

architecture Behavioral of digitalni_sat_lcd is

    ------------------------------------------------------------------------------
    -- 1. KONSTANTE SISTEMA
    ------------------------------------------------------------------------------

    constant CLK_FREQ_HZ        : integer := 50000000;   -- Frekvencija ulaznog takta: 50 MHz
    --Linija koda ispod je za simulaciju
	 --constant CLK_FREQ_HZ        : integer := 1000;
	 constant ONE_SECOND_COUNT   : integer := CLK_FREQ_HZ;-- Broj taktova potreban za jednu sekundu

    -- Vremenske konstante za LCD, izrazene u broju taktova pri taktu od 50 MHz.
    -- Jedan takt na 50 MHz traje 20 ns.

    constant T_40NS_CYCLES      : integer := 2;          -- Priblizno 40 ns
    constant T_250NS_CYCLES     : integer := 13;         -- Priblizno 250 ns
    constant T_1US_CYCLES       : integer := 50;         -- 1 us
    constant T_50US_CYCLES      : integer := 2500;       -- 50 us
    constant T_100US_CYCLES     : integer := 5000;       -- 100 us
    constant T_2MS_CYCLES       : integer := 100000;     -- 2 ms
    constant T_5MS_CYCLES       : integer := 250000;     -- 5 ms
    constant T_15MS_CYCLES      : integer := 750000;     -- 15 ms
	
	-- Skracene konstante samo za simulaciju
-- constant T_40NS_CYCLES      : integer := 2;
-- constant T_250NS_CYCLES     : integer := 3;
-- constant T_1US_CYCLES       : integer := 5;
-- constant T_50US_CYCLES      : integer := 10;
-- constant T_100US_CYCLES     : integer := 20;
-- constant T_2MS_CYCLES       : integer := 40;
-- constant T_5MS_CYCLES       : integer := 60;
-- constant T_15MS_CYCLES      : integer := 100;

    ------------------------------------------------------------------------------
    -- 2. FUNKCIJA ZA PRETVARANJE CIFRE U ASCII KARAKTER
    ------------------------------------------------------------------------------

    -- LCD ne prikazuje direktno broj 0, 1, 2 itd.
    -- On prikazuje ASCII karaktere. Zbog toga se svaka cifra pretvara u ASCII kod.
    -- ASCII kod za karakter '0' je 0x30, za '1' je 0x31 itd.

    function ascii_cifra(digit : integer) return std_logic_vector is
    begin
        case digit is
            when 0 => return x"30";  -- ASCII karakter '0'
            when 1 => return x"31";  -- ASCII karakter '1'
            when 2 => return x"32";  -- ASCII karakter '2'
            when 3 => return x"33";  -- ASCII karakter '3'
            when 4 => return x"34";  -- ASCII karakter '4'
            when 5 => return x"35";  -- ASCII karakter '5'
            when 6 => return x"36";  -- ASCII karakter '6'
            when 7 => return x"37";  -- ASCII karakter '7'
            when 8 => return x"38";  -- ASCII karakter '8'
            when 9 => return x"39";  -- ASCII karakter '9'
            when others => return x"30"; -- Zastitna vrednost, vraca karakter '0'
        end case;
    end function;

    ------------------------------------------------------------------------------
    -- 3. SIGNALI ZA DIGITALNI SAT
    ------------------------------------------------------------------------------

    signal sekunda_brojac : integer range 0 to ONE_SECOND_COUNT := 0; -- Brojac taktova do jedne sekunde
    signal tick_1s        : std_logic := '0';                         -- Impuls koji traje jedan takt svake sekunde

    signal sati           : integer range 0 to 23 := 0;               -- Brojac sati
    signal minuti         : integer range 0 to 59 := 0;               -- Brojac minuta
    signal sekunde        : integer range 0 to 59 := 0;               -- Brojac sekundi

    signal update_req     : std_logic := '1';                         -- Zahtev za osvezavanje LCD prikaza
    signal update_ack     : std_logic := '0';                         -- Potvrda da je zahtev za osvezavanje prihvacen

    ------------------------------------------------------------------------------
    -- 4. SIGNALI ZA LCD TRANSMITER
    ------------------------------------------------------------------------------

    -- LCD radi u 4-bitnom rezimu, pa se jedan bajt salje iz dva dela:
    -- prvo gornja 4 bita, zatim donja 4 bita.

    type tx_state_type is (
        TX_IDLE,            -- Transmiter miruje
        TX_HIGH_SETUP,      -- Postavljanje gornjeg nibla
        TX_HIGH_ENABLE,     -- Aktivacija Enable signala za gornji nibl
        TX_HIGH_HOLD,       -- Zadrzavanje posle gornjeg nibla
        TX_LOW_SETUP,       -- Postavljanje donjeg nibla
        TX_LOW_ENABLE,      -- Aktivacija Enable signala za donji nibl
        TX_LOW_HOLD,        -- Zadrzavanje posle donjeg nibla
        TX_WAIT_DONE        -- Cekanje da LCD obradi primljeni bajt
    );

    signal tx_state        : tx_state_type := TX_IDLE;                -- Trenutno stanje LCD transmitera
    signal tx_counter      : integer range 0 to T_2MS_CYCLES := 0;   -- Brojac za vremenska cekanja

    signal tx_start        : std_logic := '0';                        -- Signal za pokretanje slanja jednog bajta
    signal tx_busy         : std_logic := '0';                        -- Signal da je transmiter zauzet
    signal tx_done         : std_logic := '0';                        -- Signal da je slanje bajta zavrseno

    signal tx_byte_in      : std_logic_vector(7 downto 0) := (others => '0'); -- Bajt koji treba poslati
    signal tx_rs_in        : std_logic := '0';                        -- RS vrednost za trenutni bajt
    signal tx_long_wait    : std_logic := '0';                        -- Duze cekanje za spore LCD komande

    signal tx_byte_reg     : std_logic_vector(7 downto 0) := (others => '0'); -- Interno zapamcen bajt
    signal tx_rs_reg       : std_logic := '0';                        -- Interno zapamcena RS vrednost
    signal tx_wait_reg     : std_logic := '0';                        -- Interno zapamcen tip cekanja

    signal lcd_d_tx        : std_logic_vector(3 downto 0) := (others => '0'); -- Data linije iz transmitera
    signal lcd_e_tx        : std_logic := '0';                         -- Enable linija iz transmitera

    ------------------------------------------------------------------------------
    -- 5. SIGNALI ZA SIROVU LCD INICIJALIZACIJU
    ------------------------------------------------------------------------------

    -- Pre normalnog slanja komandi LCD mora da udje u 4-bitni rezim rada.
    -- To se radi posebnim redosledom slanja nibla 0011 i 0010.

    type init_state_type is (
        INIT_IDLE,              -- Pocetno stanje
        INIT_WAIT_15MS,         -- Cekanje nakon ukljucenja
        INIT_SEND_3_A_HIGH,     -- Prvo slanje nibla 0011, E = 1
        INIT_SEND_3_A_LOW,      -- Spustanje E
        INIT_SEND_3_B_HIGH,     -- Drugo slanje nibla 0011, E = 1
        INIT_SEND_3_B_LOW,      -- Spustanje E
        INIT_SEND_3_C_HIGH,     -- Trece slanje nibla 0011, E = 1
        INIT_SEND_3_C_LOW,      -- Spustanje E
        INIT_SEND_2_HIGH,       -- Slanje nibla 0010, prelaz u 4-bitni rezim
        INIT_SEND_2_LOW,        -- Spustanje E
        INIT_FINISHED           -- Sirova inicijalizacija zavrsena
    );

    signal init_state      : init_state_type := INIT_IDLE;            -- Trenutno stanje inicijalizacije
    signal init_counter    : integer range 0 to T_15MS_CYCLES := 0;   -- Brojac za cekanja tokom inicijalizacije
    signal init_done       : std_logic := '0';                        -- Signal da je inicijalizacija zavrsena

    signal lcd_d_init      : std_logic_vector(3 downto 0) := (others => '0'); -- Data linije tokom inicijalizacije
    signal lcd_e_init      : std_logic := '0';                         -- Enable signal tokom inicijalizacije

    ------------------------------------------------------------------------------
    -- 6. SIGNALI ZA GLAVNI LCD KONTROLER
    ------------------------------------------------------------------------------

    -- Ovaj FSM salje komande i karaktere LCD-u nakon zavrsene sirove inicijalizacije.

    type lcd_ctrl_state_type is (
        CTRL_WAIT_INIT,         -- Cekanje da se zavrsi sirova inicijalizacija
        CTRL_FUNC_SET,          -- Komanda 0x28
        CTRL_DISPLAY_OFF,       -- Komanda 0x08
        CTRL_CLEAR,             -- Komanda 0x01
        CTRL_ENTRY_MODE,        -- Komanda 0x06
        CTRL_DISPLAY_ON,        -- Komanda 0x0C
        CTRL_SET_ADDR,          -- Komanda 0x80

        CTRL_CHAR_H1,           -- Prva cifra sati
        CTRL_CHAR_H2,           -- Druga cifra sati
        CTRL_COLON_1,           -- Prva dvotacka
        CTRL_CHAR_M1,           -- Prva cifra minuta
        CTRL_CHAR_M2,           -- Druga cifra minuta
        CTRL_COLON_2,           -- Druga dvotacka
        CTRL_CHAR_S1,           -- Prva cifra sekundi
        CTRL_CHAR_S2,           -- Druga cifra sekundi

        CTRL_IDLE               -- Cekanje sledeceg osvezavanja
    );

    signal ctrl_state      : lcd_ctrl_state_type := CTRL_WAIT_INIT;   -- Trenutno stanje glavnog LCD kontrolera

    ------------------------------------------------------------------------------
    -- 7. SIGNALI ZA FORMATIRANJE VREMENA
    ------------------------------------------------------------------------------

    signal h_des           : integer range 0 to 2 := 0;               -- Desetice sati
    signal h_jed           : integer range 0 to 9 := 0;               -- Jedinice sati

    signal m_des           : integer range 0 to 5 := 0;               -- Desetice minuta
    signal m_jed           : integer range 0 to 9 := 0;               -- Jedinice minuta

    signal s_des           : integer range 0 to 5 := 0;               -- Desetice sekundi
    signal s_jed           : integer range 0 to 9 := 0;               -- Jedinice sekundi

begin

    ------------------------------------------------------------------------------
    -- 8. STALNE DODELE IZLAZA
    ------------------------------------------------------------------------------

    LED <= (others => '0');       -- LED diode nisu aktivno koriscene u ovom projektu
    LCD_RW <= '0';                -- LCD se koristi samo u rezimu upisa

    -- Tokom sirove inicijalizacije RS je 0 jer se salju komande.
    -- Nakon inicijalizacije RS kontrolise LCD transmiter.
    LCD_RS <= '0' when init_done = '0' else tx_rs_reg;

    -- Data i Enable linije se biraju izmedju inicijalizacione logike
    -- i normalnog transmitera.
    LCD_E <= lcd_e_init when init_done = '0' else lcd_e_tx;
    LCD_D <= lcd_d_init when init_done = '0' else lcd_d_tx;

    ------------------------------------------------------------------------------
    -- 9. RAZLAGANJE VREMENA NA DESETICE I JEDINICE
    ------------------------------------------------------------------------------

    -- Primer: ako je sati = 23, tada je h_des = 2, a h_jed = 3.
    -- Ove vrednosti se kasnije pretvaraju u ASCII karaktere.

    h_des <= sati / 10;
    h_jed <= sati mod 10;

    m_des <= minuti / 10;
    m_jed <= minuti mod 10;

    s_des <= sekunde / 10;
    s_jed <= sekunde mod 10;

    ------------------------------------------------------------------------------
    -- 10. GENERISANJE IMPULSA OD JEDNE SEKUNDE
    ------------------------------------------------------------------------------

    -- Ovaj proces od ulaznog takta 50 MHz pravi impuls tick_1s.
    -- Impuls traje jedan takt i pojavljuje se jednom u sekundi.

    process(clk, reset)
    begin
        if reset = '1' then
            sekunda_brojac <= 0;
            tick_1s <= '0';

        elsif rising_edge(clk) then
            if sekunda_brojac = ONE_SECOND_COUNT - 1 then
                sekunda_brojac <= 0;
                tick_1s <= '1';
            else
                sekunda_brojac <= sekunda_brojac + 1;
                tick_1s <= '0';
            end if;
        end if;
    end process;

    ------------------------------------------------------------------------------
    -- 11. LOGIKA DIGITALNOG SATA
    ------------------------------------------------------------------------------

    -- Ovaj proces vodi racuna o brojanju sati, minuta i sekundi.
    -- Nakon 23:59:59 sistem prelazi na 00:00:00.

    process(clk, reset)
    begin
        if reset = '1' then
            sati    <= 0;
            minuti  <= 0;
            sekunde <= 0;

        elsif rising_edge(clk) then
            if tick_1s = '1' then

                if sekunde = 59 then
                    sekunde <= 0;

                    if minuti = 59 then
                        minuti <= 0;

                        if sati = 23 then
                            sati <= 0;
                        else
                            sati <= sati + 1;
                        end if;

                    else
                        minuti <= minuti + 1;
                    end if;

                else
                    sekunde <= sekunde + 1;
                end if;

            end if;
        end if;
    end process;

    ------------------------------------------------------------------------------
    -- 12. UPRAVLJANJE ZAHTEVOM ZA OSVEZAVANJE LCD-A
    ------------------------------------------------------------------------------

    -- Signal update_req ima samo jedan izvor upravljanja.
    -- Kada prodje jedna sekunda, postavlja se zahtev za osvezavanje.
    -- Kada LCD kontroler prihvati zahtev, signal update_ack ga brise.

    process(clk, reset)
    begin
        if reset = '1' then
            update_req <= '1';

        elsif rising_edge(clk) then
            if update_ack = '1' then
                update_req <= '0';
            elsif tick_1s = '1' then
                update_req <= '1';
            end if;
        end if;
    end process;

    ------------------------------------------------------------------------------
    -- 13. SIROVA INICIJALIZACIJA LCD-A U 4-BITNI REZIM
    ------------------------------------------------------------------------------

    -- Pre slanja standardnih komandi, HD44780 LCD mora da se uvede
    -- u 4-bitni rezim rada. Zato se prvo salje nibl 0011 vise puta,
    -- a zatim nibl 0010.

    process(clk, reset)
    begin
        if reset = '1' then
            init_state   <= INIT_IDLE;
            init_counter <= 0;
            init_done    <= '0';
            lcd_d_init   <= "0000";
            lcd_e_init   <= '0';

        elsif rising_edge(clk) then

            case init_state is

                when INIT_IDLE =>
                    init_done    <= '0';
                    lcd_d_init   <= "0000";
                    lcd_e_init   <= '0';
                    init_counter <= 0;
                    init_state   <= INIT_WAIT_15MS;

                when INIT_WAIT_15MS =>
                    lcd_e_init <= '0';

                    if init_counter = T_15MS_CYCLES then
                        init_counter <= 0;
                        init_state   <= INIT_SEND_3_A_HIGH;
                    else
                        init_counter <= init_counter + 1;
                    end if;

                when INIT_SEND_3_A_HIGH =>
                    lcd_d_init <= "0011";
                    lcd_e_init <= '1';

                    if init_counter = T_250NS_CYCLES then
                        init_counter <= 0;
                        init_state   <= INIT_SEND_3_A_LOW;
                    else
                        init_counter <= init_counter + 1;
                    end if;

                when INIT_SEND_3_A_LOW =>
                    lcd_e_init <= '0';

                    if init_counter = T_5MS_CYCLES then
                        init_counter <= 0;
                        init_state   <= INIT_SEND_3_B_HIGH;
                    else
                        init_counter <= init_counter + 1;
                    end if;

                when INIT_SEND_3_B_HIGH =>
                    lcd_d_init <= "0011";
                    lcd_e_init <= '1';

                    if init_counter = T_250NS_CYCLES then
                        init_counter <= 0;
                        init_state   <= INIT_SEND_3_B_LOW;
                    else
                        init_counter <= init_counter + 1;
                    end if;

                when INIT_SEND_3_B_LOW =>
                    lcd_e_init <= '0';

                    if init_counter = T_100US_CYCLES then
                        init_counter <= 0;
                        init_state   <= INIT_SEND_3_C_HIGH;
                    else
                        init_counter <= init_counter + 1;
                    end if;

                when INIT_SEND_3_C_HIGH =>
                    lcd_d_init <= "0011";
                    lcd_e_init <= '1';

                    if init_counter = T_250NS_CYCLES then
                        init_counter <= 0;
                        init_state   <= INIT_SEND_3_C_LOW;
                    else
                        init_counter <= init_counter + 1;
                    end if;

                when INIT_SEND_3_C_LOW =>
                    lcd_e_init <= '0';

                    if init_counter = T_50US_CYCLES then
                        init_counter <= 0;
                        init_state   <= INIT_SEND_2_HIGH;
                    else
                        init_counter <= init_counter + 1;
                    end if;

                when INIT_SEND_2_HIGH =>
                    lcd_d_init <= "0010";
                    lcd_e_init <= '1';

                    if init_counter = T_250NS_CYCLES then
                        init_counter <= 0;
                        init_state   <= INIT_SEND_2_LOW;
                    else
                        init_counter <= init_counter + 1;
                    end if;

                when INIT_SEND_2_LOW =>
                    lcd_e_init <= '0';

                    if init_counter = T_50US_CYCLES then
                        init_counter <= 0;
                        init_state   <= INIT_FINISHED;
                    else
                        init_counter <= init_counter + 1;
                    end if;

                when INIT_FINISHED =>
                    lcd_d_init <= "0000";
                    lcd_e_init <= '0';
                    init_done  <= '1';

                when others =>
                    init_state <= INIT_IDLE;

            end case;
        end if;
    end process;

    ------------------------------------------------------------------------------
    -- 14. LCD TRANSMITER ZA SLANJE JEDNOG BAJTA U 4-BITNOM REZIMU
    ------------------------------------------------------------------------------

    -- Ovaj proces salje jedan 8-bitni bajt kao dva 4-bitna dela.
    -- Prvo se salje gornji nibl, zatim donji nibl.
    -- Signal LCD_E se aktivira da bi LCD prihvatio podatke.

    process(clk, reset)
    begin
        if reset = '1' then
            tx_state     <= TX_IDLE;
            tx_counter   <= 0;
            tx_busy      <= '0';
            tx_done      <= '0';
            tx_byte_reg  <= (others => '0');
            tx_rs_reg    <= '0';
            tx_wait_reg  <= '0';
            lcd_d_tx     <= "0000";
            lcd_e_tx     <= '0';

        elsif rising_edge(clk) then

            tx_done <= '0';

            case tx_state is

                when TX_IDLE =>
                    tx_busy    <= '0';
                    lcd_e_tx   <= '0';
                    lcd_d_tx   <= "0000";
                    tx_counter <= 0;

                    if tx_start = '1' then
                        tx_byte_reg <= tx_byte_in;
                        tx_rs_reg   <= tx_rs_in;
                        tx_wait_reg <= tx_long_wait;
                        tx_busy     <= '1';
                        tx_state    <= TX_HIGH_SETUP;
                    end if;

                when TX_HIGH_SETUP =>
                    lcd_d_tx <= tx_byte_reg(7 downto 4);
                    lcd_e_tx <= '0';

                    if tx_counter = T_40NS_CYCLES then
                        tx_counter <= 0;
                        tx_state   <= TX_HIGH_ENABLE;
                    else
                        tx_counter <= tx_counter + 1;
                    end if;

                when TX_HIGH_ENABLE =>
                    lcd_d_tx <= tx_byte_reg(7 downto 4);
                    lcd_e_tx <= '1';

                    if tx_counter = T_250NS_CYCLES then
                        tx_counter <= 0;
                        tx_state   <= TX_HIGH_HOLD;
                    else
                        tx_counter <= tx_counter + 1;
                    end if;

                when TX_HIGH_HOLD =>
                    lcd_e_tx <= '0';

                    if tx_counter = T_1US_CYCLES then
                        tx_counter <= 0;
                        tx_state   <= TX_LOW_SETUP;
                    else
                        tx_counter <= tx_counter + 1;
                    end if;

                when TX_LOW_SETUP =>
                    lcd_d_tx <= tx_byte_reg(3 downto 0);
                    lcd_e_tx <= '0';

                    if tx_counter = T_40NS_CYCLES then
                        tx_counter <= 0;
                        tx_state   <= TX_LOW_ENABLE;
                    else
                        tx_counter <= tx_counter + 1;
                    end if;

                when TX_LOW_ENABLE =>
                    lcd_d_tx <= tx_byte_reg(3 downto 0);
                    lcd_e_tx <= '1';

                    if tx_counter = T_250NS_CYCLES then
                        tx_counter <= 0;
                        tx_state   <= TX_LOW_HOLD;
                    else
                        tx_counter <= tx_counter + 1;
                    end if;

                when TX_LOW_HOLD =>
                    lcd_e_tx <= '0';

                    if tx_counter = T_1US_CYCLES then
                        tx_counter <= 0;
                        tx_state   <= TX_WAIT_DONE;
                    else
                        tx_counter <= tx_counter + 1;
                    end if;

                when TX_WAIT_DONE =>

                    if tx_wait_reg = '1' then
                        if tx_counter = T_2MS_CYCLES then
                            tx_counter <= 0;
                            tx_busy    <= '0';
                            tx_done    <= '1';
                            tx_state   <= TX_IDLE;
                        else
                            tx_counter <= tx_counter + 1;
                        end if;

                    else
                        if tx_counter = T_50US_CYCLES then
                            tx_counter <= 0;
                            tx_busy    <= '0';
                            tx_done    <= '1';
                            tx_state   <= TX_IDLE;
                        else
                            tx_counter <= tx_counter + 1;
                        end if;
                    end if;

                when others =>
                    tx_state <= TX_IDLE;

            end case;
        end if;
    end process;

    ------------------------------------------------------------------------------
    -- 15. GLAVNI LCD KONTROLER
    ------------------------------------------------------------------------------

    -- Ovaj proces odredjuje redosled slanja komandi i karaktera ka LCD-u.
    -- Prvo se salju komande za konfiguraciju displeja.
    -- Zatim se salju ASCII karakteri u formatu HH:MM:SS.

    process(clk, reset)
    begin
        if reset = '1' then
            ctrl_state   <= CTRL_WAIT_INIT;
            tx_start     <= '0';
            tx_byte_in   <= (others => '0');
            tx_rs_in     <= '0';
            tx_long_wait <= '0';
            update_ack   <= '0';

        elsif rising_edge(clk) then

            tx_start   <= '0';
            update_ack <= '0';

            case ctrl_state is

                when CTRL_WAIT_INIT =>
                    if init_done = '1' then
                        ctrl_state <= CTRL_FUNC_SET;
                    end if;

                when CTRL_FUNC_SET =>
                    if tx_busy = '0' then
                        tx_byte_in   <= x"28";  -- 4-bit, 2 linije, 5x8 font
                        tx_rs_in     <= '0';    -- 0 = komanda
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_DISPLAY_OFF;
                    end if;

                when CTRL_DISPLAY_OFF =>
                    if tx_done = '1' then
                        tx_byte_in   <= x"08";  -- Iskljucenje displeja
                        tx_rs_in     <= '0';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_CLEAR;
                    end if;

                when CTRL_CLEAR =>
                    if tx_done = '1' then
                        tx_byte_in   <= x"01";  -- Brisanje displeja
                        tx_rs_in     <= '0';
                        tx_long_wait <= '1';    -- Clear display trazi duze cekanje
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_ENTRY_MODE;
                    end if;

                when CTRL_ENTRY_MODE =>
                    if tx_done = '1' then
                        tx_byte_in   <= x"06";  -- Pomeranje kursora udesno
                        tx_rs_in     <= '0';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_DISPLAY_ON;
                    end if;

                when CTRL_DISPLAY_ON =>
                    if tx_done = '1' then
                        tx_byte_in   <= x"0C";  -- Displej ukljucen, kursor iskljucen
                        tx_rs_in     <= '0';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_SET_ADDR;
                    end if;

                when CTRL_SET_ADDR =>
                    if tx_done = '1' or tx_busy = '0' then
                        tx_byte_in   <= x"80";  -- Pocetak prve linije LCD-a
                        tx_rs_in     <= '0';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_CHAR_H1;
                    end if;

                when CTRL_CHAR_H1 =>
                    if tx_done = '1' then
                        tx_byte_in   <= ascii_cifra(h_des);
                        tx_rs_in     <= '1';    -- 1 = podatak
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_CHAR_H2;
                    end if;

                when CTRL_CHAR_H2 =>
                    if tx_done = '1' then
                        tx_byte_in   <= ascii_cifra(h_jed);
                        tx_rs_in     <= '1';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_COLON_1;
                    end if;

                when CTRL_COLON_1 =>
                    if tx_done = '1' then
                        tx_byte_in   <= x"3A";  -- ASCII karakter ':'
                        tx_rs_in     <= '1';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_CHAR_M1;
                    end if;

                when CTRL_CHAR_M1 =>
                    if tx_done = '1' then
                        tx_byte_in   <= ascii_cifra(m_des);
                        tx_rs_in     <= '1';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_CHAR_M2;
                    end if;

                when CTRL_CHAR_M2 =>
                    if tx_done = '1' then
                        tx_byte_in   <= ascii_cifra(m_jed);
                        tx_rs_in     <= '1';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_COLON_2;
                    end if;

                when CTRL_COLON_2 =>
                    if tx_done = '1' then
                        tx_byte_in   <= x"3A";  -- ASCII karakter ':'
                        tx_rs_in     <= '1';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_CHAR_S1;
                    end if;

                when CTRL_CHAR_S1 =>
                    if tx_done = '1' then
                        tx_byte_in   <= ascii_cifra(s_des);
                        tx_rs_in     <= '1';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_CHAR_S2;
                    end if;

                when CTRL_CHAR_S2 =>
                    if tx_done = '1' then
                        tx_byte_in   <= ascii_cifra(s_jed);
                        tx_rs_in     <= '1';
                        tx_long_wait <= '0';
                        tx_start     <= '1';
                        ctrl_state   <= CTRL_IDLE;
                    end if;

                when CTRL_IDLE =>
                    if update_req = '1' and tx_busy = '0' then
                        update_ack <= '1';
                        ctrl_state <= CTRL_SET_ADDR;
                    end if;

                when others =>
                    ctrl_state <= CTRL_WAIT_INIT;

            end case;
        end if;
    end process;

end Behavioral;