%START_ESP32_APP Open the live BER GUI for the two-ESP32 hardware link.
%   Boards: flash firmware/esp32_tx and firmware/esp32_rx with Arduino IDE
%   (firmware/README.md), plug both into USB, close the Serial Monitor,
%   then run this. Tick "Demo" to try the GUI without boards.
addpath(fullfile(fileparts(mfilename('fullpath')), 'gui'));
esp32_link_app();
