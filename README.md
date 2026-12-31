# pdn_analyzer
power distribution network analyzer
Created by Istvan Nagy

This Windows-11 GUI app lets us model a digital board power rail in frequency domain. It does not include PCB location, but rather it is more of a pre-layout tool to help us determine what components (VRM chip, decoupling capacitors) to put into our motherboard schematic. The model includes a selectable lumped or S-parameter based VRM model, lumped capacitor bank models and the load ASIC (as a current source). It displays target impedance (calculated from load transient data and Fourier estimation), PDN impedance profile, and rogue wave amplitudes. Rogue waves are computed in two ways, with MTT and with a true linear RPT algorithm. We can also simulate capacitor mounting inductances using the built-in 3D Quasi statis field solver. Automatic capacitor quantity optimization is also supported. Internally basic RUST software, with spice-like circuit engine and a field solver for the capacitors. The VRM S-par model should be obtained through measuring a VRM eval board, then smoothing and limiting it in SparCommander, then exporting it.
This took me 2 hours with Google AI Studio Gemini. The sources are in the format of a Windows PowerShell ps1 script that generates RUST language code and compiles it in command line. 

A binary EXE is included here, that does not require installation, just unzip and double click to run. To download the binary exe: click on "release_binary_pdna1p0.zip, then in the new page on the upper-right click the down-arrow button (downlaod raw file).

Changes:
Originally released on Dec 29, 2026 as version 1.0 (Commit e22b5c3).
Some fixes were applied on Dec 30 (Commit 237804a), but no uprev from 1.0. The fixes were: added capacitor tolerance analysis and derating analysis, and one bug fix in the optimizer (max cap quantity limit to match ASIC power pin count).
