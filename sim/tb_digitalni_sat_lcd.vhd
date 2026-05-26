----------------------------------------------------------------------------------
-- Testbench za digitalni_sat_lcd
-- Koristi se samo za funkcionalnu simulaciju u ISim okruzenju.
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity tb_digitalni_sat_lcd is
end tb_digitalni_sat_lcd;

architecture Behavioral of tb_digitalni_sat_lcd is

    -- Ulazni signali
    signal clk    : std_logic := '0';
    signal reset  : std_logic := '0';

    -- Izlazni signali ka LCD displeju
    signal LCD_D  : std_logic_vector(3 downto 0);
    signal LCD_E  : std_logic;
    signal LCD_RS : std_logic;
    signal LCD_RW : std_logic;

    -- LED izlazi
    signal LED    : std_logic_vector(7 downto 0);

    -- Perioda takta za 50 MHz: 20 ns
    constant CLK_PERIOD : time := 20 ns;

begin

    --------------------------------------------------------------------------
    -- Instanciranje modula koji se testira
    --------------------------------------------------------------------------

    uut: entity work.digitalni_sat_lcd
        port map (
            clk    => clk,
            reset  => reset,
            LCD_D  => LCD_D,
            LCD_E  => LCD_E,
            LCD_RS => LCD_RS,
            LCD_RW => LCD_RW,
            LED    => LED
        );

    --------------------------------------------------------------------------
    -- Generisanje taktnog signala
    --------------------------------------------------------------------------

    clk_process : process
    begin
        clk <= '0';
        wait for CLK_PERIOD / 2;
        clk <= '1';
        wait for CLK_PERIOD / 2;
    end process;

    --------------------------------------------------------------------------
    -- Test sekvenca
    --------------------------------------------------------------------------

    stim_proc : process
    begin
        -- Aktivacija reseta
        reset <= '1';
        wait for 200 ns;

        -- Deaktivacija reseta
        reset <= '0';

        -- Vreme simulacije
        wait for 30 ms;

        wait;
    end process;

end Behavioral;