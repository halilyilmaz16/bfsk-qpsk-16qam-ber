%START_APP Open the unified EE451 BER app (BFSK, QPSK and 16-QAM in one window).
%   Run this from the repository root. The app itself is a single file,
%   gui/ee451_ber_app.m, that needs only base MATLAB.
addpath(fullfile(fileparts(mfilename('fullpath')), 'gui'));
ee451_ber_app;
