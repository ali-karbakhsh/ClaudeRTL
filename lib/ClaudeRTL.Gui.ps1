#requires -Version 5.1
Set-StrictMode -Version Latest

function Initialize-ClaudeRtlDwmHelper {
    if ('ClaudeRtl.DwmHelper' -as [type]) {
        return
    }
    $cs = @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace ClaudeRtl
{
    public static class DwmHelper
    {
        [DllImport("dwmapi.dll", PreserveSig = true)]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        private const int DWMWA_USE_IMMERSIVE_DARK_MODE = 20;
        private const int DWMWA_WINDOW_CORNER_PREFERENCE = 33;
        private const int DWMWA_SYSTEMBACKDROP_TYPE = 38;

        private const int DWMWCP_ROUND = 2;
        private const int DWMSBT_MAINWINDOW = 2;      // Mica
        private const int DWMSBT_TRANSIENTWINDOW = 3; // Acrylic
        private const int DWMSBT_TABBEDWINDOW = 4;    // Mica Alt

        public static int GetWindowsBuildNumber()
        {
            try
            {
                using (RegistryKey key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
                {
                    if (key != null)
                    {
                        object val = key.GetValue("CurrentBuildNumber") ?? key.GetValue("CurrentBuild");
                        int b;
                        if (val != null && int.TryParse(val.ToString(), out b))
                        {
                            return b;
                        }
                    }
                }
            }
            catch { }
            return Environment.OSVersion.Version.Build;
        }

        public static bool ApplyLiquidGlass(IntPtr hwnd)
        {
            if (hwnd == IntPtr.Zero) return false;
            int build = GetWindowsBuildNumber();
            bool backdropOk = false;

            try
            {
                int dark = 1;
                if (build >= 18362)
                {
                    DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, ref dark, sizeof(int));
                }

                if (build >= 22000)
                {
                    int corner = DWMWCP_ROUND;
                    DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, ref corner, sizeof(int));
                }

                if (build >= 22621)
                {
                    int[] modes = new int[] { DWMSBT_TABBEDWINDOW, DWMSBT_TRANSIENTWINDOW, DWMSBT_MAINWINDOW };
                    for (int i = 0; i < modes.Length; i++)
                    {
                        int mode = modes[i];
                        if (DwmSetWindowAttribute(hwnd, DWMWA_SYSTEMBACKDROP_TYPE, ref mode, sizeof(int)) == 0)
                        {
                            backdropOk = true;
                            break;
                        }
                    }
                }
            }
            catch
            {
                backdropOk = false;
            }
            return backdropOk;
        }
    }
}
'@
    Add-Type -TypeDefinition $cs -Language CSharp -ErrorAction Stop | Out-Null
}

function Resolve-ClaudeRtlUiFontFamily {
    param([string]$ScriptRoot = '')

    try {
        Add-Type -AssemblyName PresentationCore -ErrorAction SilentlyContinue
    } catch {}

    # 1. Optional bundled UI TTF (e.g. lib\ui\Vazirmatn-Regular.ttf)
    if ($ScriptRoot) {
        $candidates = @(
            (Join-Path $ScriptRoot 'lib\ui\Vazirmatn-Regular.ttf'),
            (Join-Path $ScriptRoot 'lib\ui\Vazirmatn.ttf')
        )
        foreach ($c in $candidates) {
            if (Test-Path -LiteralPath $c) {
                $uri = ([Uri](Split-Path $c -Parent)).AbsoluteUri
                return "$uri/#Vazirmatn, Segoe UI Variable Text, Segoe UI, Tahoma"
            }
        }
    }

    # 2. Installed system/user Vazirmatn in WPF font cache
    try {
        $hasVazir = [System.Windows.Media.Fonts]::SystemFontFamilies | Where-Object { $_.Source -eq 'Vazirmatn' } | Select-Object -First 1
        if ($null -ne $hasVazir) {
            return 'Vazirmatn, Segoe UI Variable Text, Segoe UI, Tahoma'
        }
    } catch {}

    # 3. Direct per-user Fonts folder check (Windows 10/11)
    try {
        $userFont = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts\Vazirmatn-Regular.ttf'
        if (Test-Path -LiteralPath $userFont) {
            $uri = ([Uri](Split-Path $userFont -Parent)).AbsoluteUri
            return "$uri/#Vazirmatn, Segoe UI Variable Text, Segoe UI, Tahoma"
        }
    } catch {}

    return 'Segoe UI Variable Text, Segoe UI, Tahoma'
}

function Resolve-ClaudeRtlPreviewFontInfo {
    param(
        [string]$ScriptRoot = '',
        [string]$Preset = 'vazirmatn',
        [string]$CustomFontPath = '',
        [string]$CustomFontName = '',
        [string]$UiFontFamily = 'Segoe UI Variable Text, Segoe UI, Tahoma'
    )

    $fallbackSystem = 'Segoe UI Variable Text, Segoe UI, Tahoma'
    $hasBuiltInIy = $false
    if ($ScriptRoot) {
        $hasBuiltInIy = Test-BuiltInIranYekanAvailable -PayloadDir (Join-Path $ScriptRoot 'lib\payload')
    }
    if ($Preset -eq 'iranyekan' -and $hasBuiltInIy) {
        # 1. Optional bundled UI TTF for IRANYekan
        if ($ScriptRoot) {
            foreach ($sub in @('lib\ui\iranyekan', 'lib\ui')) {
                $dir = Join-Path $ScriptRoot $sub
                if (Test-Path -LiteralPath $dir) {
                    $ttf = Get-ChildItem -LiteralPath $dir -Filter '*yekan*.ttf' -ErrorAction SilentlyContinue | Select-Object -First 1
                    if ($null -ne $ttf) {
                        try {
                            $fams = @([System.Windows.Media.Fonts]::GetFontFamilies((New-Object Uri($ttf.FullName))))
                            if ($fams.Count -gt 0) {
                                $uri = ([Uri]$ttf.DirectoryName).AbsoluteUri
                                $famName = ($fams[0].Source -split '#')[-1]
                                return [PSCustomObject]@{
                                    FontFamily         = "$uri/#$famName, $fallbackSystem"
                                    HasTruePreviewFont = $true
                                    BadgeText          = 'Live Preview • IRANYekan'
                                    CodeFontName       = 'IRANYekan'
                                    SentenceFontLabel  = 'ایران‌یکان'
                                    NoteText           = ''
                                }
                            }
                        } catch {}
                    }
                }
            }
        }
        # 2. Installed Windows / Per-User IRANYekan TTF
        try {
            $sysIy = [System.Windows.Media.Fonts]::SystemFontFamilies | Where-Object { $_.Source -match '^(?:IRAN\s?Yekan|IRANYekanX)' } | Select-Object -First 1
            if ($null -ne $sysIy) {
                return [PSCustomObject]@{
                    FontFamily         = "$($sysIy.Source), $fallbackSystem"
                    HasTruePreviewFont = $true
                    BadgeText          = 'Live Preview • IRANYekan'
                    CodeFontName       = 'IRANYekan'
                    SentenceFontLabel  = 'ایران‌یکان'
                    NoteText           = ''
                }
            }
        } catch {}
        foreach ($fontFolder in @((Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'), 'C:\Windows\Fonts')) {
            if ($fontFolder -and (Test-Path -LiteralPath $fontFolder)) {
                $iyFile = Get-ChildItem -LiteralPath $fontFolder -Filter '*yekan*.ttf' -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($null -ne $iyFile) {
                    try {
                        $fams = @([System.Windows.Media.Fonts]::GetFontFamilies((New-Object Uri($iyFile.FullName))))
                        if ($fams.Count -gt 0) {
                            $uri = ([Uri]$iyFile.DirectoryName).AbsoluteUri
                            $famName = ($fams[0].Source -split '#')[-1]
                            return [PSCustomObject]@{
                                FontFamily         = "$uri/#$famName, $fallbackSystem"
                                HasTruePreviewFont = $true
                                BadgeText          = 'Live Preview • IRANYekan'
                                CodeFontName       = 'IRANYekan'
                                SentenceFontLabel  = 'ایران‌یکان'
                                NoteText           = ''
                            }
                        }
                    } catch {}
                }
            }
        }
        return [PSCustomObject]@{
            FontFamily         = $fallbackSystem
            HasTruePreviewFont = $false
            BadgeText          = 'Live Preview • IRANYekan'
            CodeFontName       = 'IRANYekan'
            SentenceFontLabel  = 'ایران‌یکان'
            NoteText           = 'پیش‌نمایش روی فونت سیستم است؛ ۸ وزن آفلاین ایران‌یکان هنگام پچ در کلاد اعمال می‌شوند.'
        }
    }

    if ($Preset -eq 'custom' -and $CustomFontPath -and (Test-Path -LiteralPath $CustomFontPath -PathType Leaf)) {
        $disp = if ($CustomFontName) { $CustomFontName } else { [System.IO.Path]::GetFileNameWithoutExtension($CustomFontPath) }
        $ext = [System.IO.Path]::GetExtension($CustomFontPath).ToLowerInvariant()
        if ($ext -eq '.ttf' -or $ext -eq '.otf') {
            try {
                $fams = @([System.Windows.Media.Fonts]::GetFontFamilies((New-Object Uri($CustomFontPath))))
                if ($fams.Count -gt 0) {
                    $dirUri = ([Uri](Split-Path $CustomFontPath -Parent)).AbsoluteUri
                    $famName = ($fams[0].Source -split '#')[-1]
                    return [PSCustomObject]@{
                        FontFamily         = "$dirUri/#$famName, $fallbackSystem"
                        HasTruePreviewFont = $true
                        BadgeText          = "Live Preview • $disp"
                        CodeFontName       = $disp
                        SentenceFontLabel  = $disp
                        NoteText           = ''
                    }
                }
            } catch {}
        }
        return [PSCustomObject]@{
            FontFamily         = $UiFontFamily
            HasTruePreviewFont = $false
            BadgeText          = "Live Preview • $disp"
            CodeFontName       = $disp
            SentenceFontLabel  = $disp
            NoteText           = 'پیش‌نمایش فایل وب (.woff/.woff2) پس از پچ در کلاد دسکتاپ نمایش داده می‌شود.'
        }
    }

    return [PSCustomObject]@{
        FontFamily         = $UiFontFamily
        HasTruePreviewFont = ($UiFontFamily -match 'Vazirmatn')
        BadgeText          = 'Live Preview • Vazirmatn'
        CodeFontName       = 'Vazirmatn'
        SentenceFontLabel  = 'وزیرمتن'
        NoteText           = ''
    }
}

function Resolve-ClaudeRtlPreviewCodeFontInfo {
    param(
        [string]$ScriptRoot = '',
        [string]$CodePreset = 'jetbrains',
        [string]$CustomCodeFontPath = '',
        [string]$CustomCodeFontName = ''
    )

    if ($CodePreset -eq 'cascadia') {
        return [PSCustomObject]@{
            FontFamily   = 'Cascadia Code, Cascadia Mono, Consolas'
            DisplayLabel = 'Cascadia Code'
            ShortSummary = 'Cascadia Code • فونت مدرن ویندوز ۱۱ (با پشتیبانی از Ligatures)'
        }
    }

    if ($CodePreset -eq 'default') {
        return [PSCustomObject]@{
            FontFamily   = 'Consolas, Courier New'
            DisplayLabel = 'Native Mono'
            ShortSummary = 'فونت پیش‌فرض کلاد + لایه فارسی ClaudeRTL-CodeFa'
        }
    }

    if ($CodePreset -eq 'custom' -and $CustomCodeFontPath -and (Test-Path -LiteralPath $CustomCodeFontPath -PathType Leaf)) {
        $disp = if ($CustomCodeFontName) { $CustomCodeFontName } else { [System.IO.Path]::GetFileNameWithoutExtension($CustomCodeFontPath) }
        $ext = [System.IO.Path]::GetExtension($CustomCodeFontPath).ToLowerInvariant()
        if ($ext -eq '.ttf' -or $ext -eq '.otf') {
            try {
                $fams = @([System.Windows.Media.Fonts]::GetFontFamilies((New-Object Uri($CustomCodeFontPath))))
                if ($fams.Count -gt 0) {
                    $dirUri = ([Uri](Split-Path $CustomCodeFontPath -Parent)).AbsoluteUri
                    $famName = ($fams[0].Source -split '#')[-1]
                    return [PSCustomObject]@{
                        FontFamily   = "$dirUri/#$famName, Consolas"
                        DisplayLabel = $disp
                        ShortSummary = "$disp • $CustomCodeFontPath"
                    }
                }
            } catch {}
        }
        return [PSCustomObject]@{
            FontFamily   = 'Consolas, Courier New'
            DisplayLabel = $disp
            ShortSummary = "$disp • $CustomCodeFontPath"
        }
    }

    if ($ScriptRoot) {
        $jbTtf = Join-Path $ScriptRoot 'lib\ui\JetBrainsMono-Regular.ttf'
        if (Test-Path -LiteralPath $jbTtf -PathType Leaf) {
            try {
                $fams = @([System.Windows.Media.Fonts]::GetFontFamilies((New-Object Uri($jbTtf))))
                if ($fams.Count -gt 0) {
                    $dirUri = ([Uri](Split-Path $jbTtf -Parent)).AbsoluteUri
                    $famName = ($fams[0].Source -split '#')[-1]
                    return [PSCustomObject]@{
                        FontFamily   = "$dirUri/#$famName, Consolas"
                        DisplayLabel = 'JetBrains Mono'
                        ShortSummary = 'JetBrains Mono Variable (100–800) + ClaudeRTL-CodeFa • آفلاین داخلی'
                    }
                }
            } catch {}
        }
    }

    return [PSCustomObject]@{
        FontFamily   = 'JetBrains Mono, Cascadia Code, Consolas'
        DisplayLabel = 'JetBrains Mono'
        ShortSummary = 'JetBrains Mono Variable (100–800) + ClaudeRTL-CodeFa • آفلاین داخلی'
    }
}

function Get-ClaudeRtlMainWindowXaml {
    param([string]$UiFontFamily = 'Vazirmatn, Segoe UI Variable Text, Segoe UI, Tahoma')

    $safeFont = [System.Security.SecurityElement]::Escape($UiFontFamily)
    $template = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Claude Desktop RTL"
        Width="1040" Height="765" MinWidth="920" MinHeight="660"
        WindowStartupLocation="CenterScreen"
        WindowStyle="None"
        AllowsTransparency="False"
        ResizeMode="CanResize"
        FlowDirection="RightToLeft"
        Background="#01141311" Foreground="#F3F1EC"
        FontFamily="__UI_FONT__">
    <WindowChrome.WindowChrome>
        <WindowChrome CaptionHeight="48"
                      ResizeBorderThickness="6"
                      CornerRadius="0"
                      GlassFrameThickness="-1"
                      UseAeroCaptionButtons="False"/>
    </WindowChrome.WindowChrome>

    <Window.Resources>
        <LinearGradientBrush x:Key="GlassCardBorder" StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#2CFFFFFF" Offset="0"/>
            <GradientStop Color="#12FFFFFF" Offset="0.5"/>
            <GradientStop Color="#0BFFFFFF" Offset="1"/>
        </LinearGradientBrush>
        <LinearGradientBrush x:Key="WarmCardBorder" StartPoint="0,0" EndPoint="1,1">
            <GradientStop Color="#32D97757" Offset="0"/>
            <GradientStop Color="#14FFFFFF" Offset="1"/>
        </LinearGradientBrush>

        <Style TargetType="TextBlock">
            <Setter Property="Foreground" Value="#F3F1EC"/>
        </Style>

        <!-- Glass Card -->
        <Style x:Key="GlassCard" TargetType="Border">
            <Setter Property="Background" Value="#CC1F1D1A"/>
            <Setter Property="BorderBrush" Value="{StaticResource GlassCardBorder}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="14"/>
            <Setter Property="Padding" Value="14,12"/>
        </Style>

        <!-- Slim Translucent ScrollBar (6px, no arrows) -->
        <Style x:Key="ScrollThumbStyle" TargetType="Thumb">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="IsTabStop" Value="False"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Thumb">
                        <Border x:Name="thumbBd" Background="#36FFFFFF" CornerRadius="3" Margin="1"/>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="thumbBd" Property="Background" Value="#5EFFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsDragging" Value="True">
                                <Setter TargetName="thumbBd" Property="Background" Value="#88D97757"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="ScrollBar">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="Width" Value="6"/>
            <Setter Property="MinWidth" Value="6"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Grid Background="Transparent">
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.DecreaseRepeatButton>
                                    <RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" IsTabStop="False"/>
                                </Track.DecreaseRepeatButton>
                                <Track.Thumb>
                                    <Thumb Style="{StaticResource ScrollThumbStyle}"/>
                                </Track.Thumb>
                                <Track.IncreaseRepeatButton>
                                    <RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" IsTabStop="False"/>
                                </Track.IncreaseRepeatButton>
                            </Track>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="Orientation" Value="Horizontal">
                    <Setter Property="Width" Value="Auto"/>
                    <Setter Property="MinWidth" Value="0"/>
                    <Setter Property="Height" Value="6"/>
                    <Setter Property="MinHeight" Value="6"/>
                    <Setter Property="Template">
                        <Setter.Value>
                            <ControlTemplate TargetType="ScrollBar">
                                <Grid Background="Transparent">
                                    <Track x:Name="PART_Track" IsDirectionReversed="False">
                                        <Track.DecreaseRepeatButton>
                                            <RepeatButton Command="ScrollBar.PageLeftCommand" Opacity="0" IsTabStop="False"/>
                                        </Track.DecreaseRepeatButton>
                                        <Track.Thumb>
                                            <Thumb Style="{StaticResource ScrollThumbStyle}"/>
                                        </Track.Thumb>
                                        <Track.IncreaseRepeatButton>
                                            <RepeatButton Command="ScrollBar.PageRightCommand" Opacity="0" IsTabStop="False"/>
                                        </Track.IncreaseRepeatButton>
                                    </Track>
                                </Grid>
                            </ControlTemplate>
                        </Setter.Value>
                    </Setter>
                </Trigger>
            </Style.Triggers>
        </Style>

        <!-- Custom Dark Glass Buttons -->
        <Style x:Key="PrimaryTerracottaBtn" TargetType="Button">
            <Setter Property="Background" Value="#D97757"/>
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Padding" Value="18,9"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="BorderBrush" Value="#38FFFFFF"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="10" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#E48768"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#C26546"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bd" Property="Opacity" Value="0.42"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SecondaryGlassBtn" TargetType="Button">
            <Setter Property="Background" Value="#14FFFFFF"/>
            <Setter Property="Foreground" Value="#EAE7DF"/>
            <Setter Property="FontWeight" Value="Medium"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Padding" Value="13,7"/>
            <Setter Property="BorderBrush" Value="#24FFFFFF"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="9" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#22FFFFFF"/>
                                <Setter TargetName="bd" Property="BorderBrush" Value="#36FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#0EFFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bd" Property="Opacity" Value="0.42"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="RoseGlassBtn" TargetType="Button">
            <Setter Property="Background" Value="#1AE06C6C"/>
            <Setter Property="Foreground" Value="#F3B8B8"/>
            <Setter Property="FontWeight" Value="Medium"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Padding" Value="14,9"/>
            <Setter Property="BorderBrush" Value="#4CE06C6C"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="10" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#2CE06C6C"/>
                                <Setter TargetName="bd" Property="BorderBrush" Value="#77E06C6C"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#3DE06C6C"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bd" Property="Opacity" Value="0.38"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="GhostLinkBtn" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#A9A39A"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Padding" Value="8,4"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#14FFFFFF"/>
                                <Setter Property="Foreground" Value="#F3F1EC"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="LogDrawerToggleStyle" TargetType="ToggleButton">
            <Setter Property="Background" Value="#10FFFFFF"/>
            <Setter Property="Foreground" Value="#A9A39A"/>
            <Setter Property="BorderBrush" Value="#1FFFFFFF"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Padding" Value="11,6"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ToggleButton">
                        <Border x:Name="bd" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="8" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#1CFFFFFF"/>
                                <Setter Property="Foreground" Value="#F3F1EC"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#20D97757"/>
                                <Setter TargetName="bd" Property="BorderBrush" Value="#55D97757"/>
                                <Setter Property="Foreground" Value="#F3F1EC"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Custom Caption Buttons (Min / Close) -->
        <Style x:Key="CaptionWinBtn" TargetType="Button">
            <Setter Property="Width" Value="34"/>
            <Setter Property="Height" Value="28"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#A9A39A"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#18FFFFFF"/>
                                <Setter Property="Foreground" Value="#F3F1EC"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="CaptionCloseBtn" TargetType="Button" BasedOn="{StaticResource CaptionWinBtn}">
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#CCE05252"/>
                                <Setter Property="Foreground" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Custom Dark Glass ComboBox -->
        <Style TargetType="ComboBoxItem">
            <Setter Property="Foreground" Value="#F3F1EC"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Padding" Value="10,7"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBoxItem">
                        <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="7" Padding="{TemplateBinding Padding}" Margin="3,1">
                            <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsHighlighted" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#24FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="bd" Property="Background" Value="#2ED97757"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <ControlTemplate x:Key="GlassComboBoxToggle" TargetType="ToggleButton">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition/>
                    <ColumnDefinition Width="26"/>
                </Grid.ColumnDefinitions>
                <Border x:Name="bd" Grid.ColumnSpan="2"
                        Background="#CC191815" BorderBrush="#28FFFFFF" BorderThickness="1" CornerRadius="9"/>
                <Path x:Name="arrow" Grid.Column="1" HorizontalAlignment="Center" VerticalAlignment="Center"
                      Fill="#A9A39A" Data="M 0 0 L 4.5 4.5 L 9 0 Z" Width="9" Height="5" Stretch="Uniform"/>
            </Grid>
            <ControlTemplate.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter TargetName="bd" Property="Background" Value="#EE24221E"/>
                    <Setter TargetName="bd" Property="BorderBrush" Value="#44FFFFFF"/>
                    <Setter TargetName="arrow" Property="Fill" Value="#F3F1EC"/>
                </Trigger>
                <Trigger Property="IsChecked" Value="True">
                    <Setter TargetName="bd" Property="BorderBrush" Value="#D97757"/>
                </Trigger>
            </ControlTemplate.Triggers>
        </ControlTemplate>

        <Style x:Key="GlassComboBox" TargetType="ComboBox">
            <Setter Property="Foreground" Value="#F3F1EC"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Height" Value="32"/>
            <Setter Property="SnapsToDevicePixels" Value="True"/>
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="ScrollViewer.HorizontalScrollBarVisibility" Value="Auto"/>
            <Setter Property="ScrollViewer.VerticalScrollBarVisibility" Value="Auto"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <ToggleButton Name="ToggleButton" Template="{StaticResource GlassComboBoxToggle}"
                                          Focusable="False"
                                          IsChecked="{Binding Path=IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}"
                                          ClickMode="Press"/>
                            <ContentPresenter Name="ContentSite" IsHitTestVisible="False"
                                              Content="{TemplateBinding SelectionBoxItem}"
                                              ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                                              Margin="10,0,28,0" VerticalAlignment="Center" HorizontalAlignment="Left"/>
                            <Popup Name="Popup" Placement="Bottom" PlacementTarget="{Binding RelativeSource={RelativeSource TemplatedParent}}"
                                   IsOpen="{TemplateBinding IsDropDownOpen}" AllowsTransparency="True" Focusable="False" PopupAnimation="Slide">
                                <Border x:Name="DropDownBorder"
                                        MinWidth="{TemplateBinding ActualWidth}"
                                        MaxHeight="220" Margin="0,4,0,0" Padding="3"
                                        Background="#F423211E" BorderBrush="#34FFFFFF" BorderThickness="1" CornerRadius="10">
                                    <ScrollViewer Margin="0" SnapsToDevicePixels="True">
                                        <StackPanel IsItemsHost="True" KeyboardNavigation.DirectionalNavigation="Contained"/>
                                    </ScrollViewer>
                                </Border>
                            </Popup>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Custom Slim Slider (Terracotta active track + crisp circle thumb) -->
        <Style x:Key="SliderRepeatFill" TargetType="RepeatButton">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="IsTabStop" Value="False"/>
            <Setter Property="Focusable" Value="False"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="RepeatButton">
                        <Border Height="4" CornerRadius="2" Background="#D97757" VerticalAlignment="Center"/>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SliderRepeatEmpty" TargetType="RepeatButton">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="IsTabStop" Value="False"/>
            <Setter Property="Focusable" Value="False"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="RepeatButton">
                        <Border Height="4" Background="Transparent" VerticalAlignment="Center"/>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SliderThumbStyle" TargetType="Thumb">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="Width" Value="15"/>
            <Setter Property="Height" Value="15"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Thumb">
                        <Border x:Name="knob" Width="15" Height="15" CornerRadius="8"
                                Background="#F6F4EE" BorderBrush="#D97757" BorderThickness="2.2"/>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="knob" Property="Background" Value="#FFFFFF"/>
                                <Setter TargetName="knob" Property="BorderBrush" Value="#E88B6C"/>
                            </Trigger>
                            <Trigger Property="IsDragging" Value="True">
                                <Setter TargetName="knob" Property="Background" Value="#D97757"/>
                                <Setter TargetName="knob" Property="BorderBrush" Value="#FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="GlassSlider" TargetType="Slider">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="SnapsToDevicePixels" Value="True"/>
            <Setter Property="Height" Value="22"/>
            <Setter Property="IsMoveToPointEnabled" Value="True"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Slider">
                        <Grid VerticalAlignment="Center">
                            <Border Height="4" CornerRadius="2" Background="#2E2B27" VerticalAlignment="Center"/>
                            <Track x:Name="PART_Track">
                                <Track.DecreaseRepeatButton>
                                    <RepeatButton Style="{StaticResource SliderRepeatFill}" Command="Slider.DecreaseLarge"/>
                                </Track.DecreaseRepeatButton>
                                <Track.Thumb>
                                    <Thumb Style="{StaticResource SliderThumbStyle}"/>
                                </Track.Thumb>
                                <Track.IncreaseRepeatButton>
                                    <RepeatButton Style="{StaticResource SliderRepeatEmpty}" Command="Slider.IncreaseLarge"/>
                                </Track.IncreaseRepeatButton>
                            </Track>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Modern Capsule ToggleSwitch (CheckBox) -->
        <Style x:Key="GlassToggleSwitch" TargetType="CheckBox">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="Foreground" Value="#F3F1EC"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <Grid Background="Transparent">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>
                            <ContentPresenter Grid.Column="0" VerticalAlignment="Center" HorizontalAlignment="Left"/>
                            <Border x:Name="track" Grid.Column="1" Width="38" Height="21" CornerRadius="10.5"
                                    FlowDirection="LeftToRight"
                                    Background="#2B2823" BorderBrush="#38FFFFFF" BorderThickness="1"
                                    VerticalAlignment="Center" Margin="12,0,0,0">
                                <Border x:Name="knob" Width="15" Height="15" CornerRadius="7.5"
                                        Background="#DDD9D0" HorizontalAlignment="Left" VerticalAlignment="Center" Margin="2,0"/>
                            </Border>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="track" Property="Background" Value="#38342D"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="track" Property="Background" Value="#D97757"/>
                                <Setter TargetName="track" Property="BorderBrush" Value="#55FFFFFF"/>
                                <Setter TargetName="knob" Property="HorizontalAlignment" Value="Right"/>
                                <Setter TargetName="knob" Property="Background" Value="#FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.45"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <!-- Value Badge Pill -->
        <Style x:Key="ValuePillBorder" TargetType="Border">
            <Setter Property="Background" Value="#14FFFFFF"/>
            <Setter Property="BorderBrush" Value="#20FFFFFF"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="7"/>
            <Setter Property="Padding" Value="8,2"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
        </Style>

        <!-- Slim ProgressBar -->
        <Style x:Key="SlimProgressBar" TargetType="ProgressBar">
            <Setter Property="OverridesDefaultStyle" Value="True"/>
            <Setter Property="Height" Value="4"/>
            <Setter Property="Background" Value="#26FFFFFF"/>
            <Setter Property="Foreground" Value="#D97757"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ProgressBar">
                        <Border CornerRadius="2" Background="{TemplateBinding Background}" ClipToBounds="True">
                            <Grid>
                                <Border x:Name="PART_Track"/>
                                <Border x:Name="PART_Indicator" CornerRadius="2" Background="{TemplateBinding Foreground}" HorizontalAlignment="Left"/>
                            </Grid>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <!-- Root Shell Surface -->
    <Border x:Name="RootShellBorder" Background="#BE141311" BorderBrush="#26FFFFFF" BorderThickness="1">
        <Grid>
            <!-- Subtle top-right terracotta ambient glow -->
            <Border IsHitTestVisible="False">
                <Border.Background>
                    <RadialGradientBrush GradientOrigin="0.92,0.04" Center="0.92,0.04" RadiusX="0.55" RadiusY="0.45">
                        <GradientStop Color="#16D97757" Offset="0"/>
                        <GradientStop Color="#00141311" Offset="1"/>
                    </RadialGradientBrush>
                </Border.Background>
            </Border>

            <Grid Margin="16,0,16,14">
                <Grid.RowDefinitions>
                    <RowDefinition Height="48"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <!-- Row 0: Custom Draggable Title Bar (48px) -->
                <Grid x:Name="HeaderBar" Grid.Row="0" Background="Transparent">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>

                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <!-- Minimal Vector Sunburst Emblem (Not Emoji) -->
                        <Border Width="28" Height="28" CornerRadius="8" Background="#22D97757" BorderBrush="#44D97757" BorderThickness="1" Margin="0,0,10,0">
                            <Path Fill="#D97757" Width="15" Height="15" Stretch="Uniform"
                                  HorizontalAlignment="Center" VerticalAlignment="Center"
                                  Data="M12,1.5 L13.7,8.1 L19.4,4.6 L15.9,10.3 L22.5,12 L15.9,13.7 L19.4,19.4 L13.7,15.9 L12,22.5 L10.3,15.9 L4.6,19.4 L8.1,13.7 L1.5,12 L8.1,10.3 L4.6,4.6 L10.3,8.1 Z"/>
                        </Border>
                        <TextBlock Text="Claude Desktop RTL" FontSize="13.5" FontWeight="SemiBold" VerticalAlignment="Center" Foreground="#F3F1EC"/>
                        <TextBlock Text="•" Margin="8,0" VerticalAlignment="Center" Foreground="#5A554E" FontSize="12"/>
                        <TextBlock Text="بهینه‌ساز تایپوگرافی و راست‌چین فارسی" FontSize="11.5" VerticalAlignment="Center" Foreground="#A9A39A"/>
                    </StackPanel>

                    <StackPanel Grid.Column="1" Orientation="Horizontal" FlowDirection="LeftToRight" VerticalAlignment="Center">
                        <Button x:Name="BtnWinClose" Style="{StaticResource CaptionCloseBtn}" ToolTip="بستن پنجره">
                            <Path Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.35" Width="10" Height="10" Data="M 1,1 L 9,9 M 9,1 L 1,9"/>
                        </Button>
                        <Button x:Name="BtnWinMin" Style="{StaticResource CaptionWinBtn}" ToolTip="کوچک‌کردن" Margin="4,0,0,0">
                            <Path Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Button}}" StrokeThickness="1.35" Width="10" Height="1" Data="M 0,0.5 L 10,0.5"/>
                        </Button>
                    </StackPanel>
                </Grid>

                <!-- Row 1: Compact Unified Glass Status Bar -->
                <Border Grid.Row="1" Style="{StaticResource GlassCard}" Padding="14,10" Margin="0,2,0,12">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <!-- Top line: Installation selector + metadata + action shortcuts -->
                        <Grid Grid.Row="0" Margin="0,0,0,10">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="Auto"/>
                                <ColumnDefinition Width="230"/>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="Auto"/>
                            </Grid.ColumnDefinitions>

                            <TextBlock Grid.Column="0" Text="نصب کلاد:" VerticalAlignment="Center" Foreground="#A9A39A" FontSize="11.5" Margin="0,0,8,0"/>
                            <ComboBox x:Name="CmbInstallations" Grid.Column="1" Style="{StaticResource GlassComboBox}"/>

                            <Border Grid.Column="2" Margin="10,0" HorizontalAlignment="Left" VerticalAlignment="Center"
                                    Background="#12FFFFFF" CornerRadius="7" Padding="9,4">
                                <TextBlock x:Name="TxtInstallInfo" FlowDirection="LeftToRight" Text="Scanning..."
                                           Foreground="#C9C4BA" FontSize="11.5"/>
                            </Border>

                            <StackPanel Grid.Column="3" Orientation="Horizontal" VerticalAlignment="Center">
                                <Button x:Name="BtnCloseClaude" Style="{StaticResource SecondaryGlassBtn}" Content="بستن کلاد" Padding="11,6" Margin="0,0,6,0"/>
                                <Button x:Name="BtnLaunchClaude" Style="{StaticResource SecondaryGlassBtn}" Content="اجرای کلاد" Padding="11,6" Margin="0,0,6,0"/>
                                <Button x:Name="BtnRefresh" Style="{StaticResource SecondaryGlassBtn}" Content="بروزرسانی" Padding="11,6"/>
                            </StackPanel>
                        </Grid>

                        <!-- Bottom line: 4 Status Pills + Admin Pill -->
                        <WrapPanel Grid.Row="1" Orientation="Horizontal">
                            <!-- Patch pill -->
                            <Border x:Name="PillPatch" Background="#14FFFFFF" BorderBrush="#1CFFFFFF" BorderThickness="1" CornerRadius="8" Padding="10,4" Margin="0,0,8,0">
                                <StackPanel Orientation="Horizontal">
                                    <Ellipse x:Name="DotPatch" Width="7" Height="7" Fill="#A9A39A" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                    <TextBlock Text="وضعیت پچ:" Foreground="#A9A39A" FontSize="11" Margin="0,0,5,0" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtPatchState" Text="..." FontSize="11.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Border>

                            <!-- Backup pill -->
                            <Border x:Name="PillBackup" Background="#14FFFFFF" BorderBrush="#1CFFFFFF" BorderThickness="1" CornerRadius="8" Padding="10,4" Margin="0,0,8,0">
                                <StackPanel Orientation="Horizontal">
                                    <Ellipse x:Name="DotBackup" Width="7" Height="7" Fill="#A9A39A" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                    <TextBlock Text="بکاپ اصلی:" Foreground="#A9A39A" FontSize="11" Margin="0,0,5,0" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtBackupState" Text="..." FontSize="11.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Border>

                            <!-- Cowork pill -->
                            <Border x:Name="PillCowork" Background="#14FFFFFF" BorderBrush="#1CFFFFFF" BorderThickness="1" CornerRadius="8" Padding="10,4" Margin="0,0,8,0">
                                <StackPanel Orientation="Horizontal">
                                    <Ellipse x:Name="DotCowork" Width="7" Height="7" Fill="#A9A39A" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                    <TextBlock Text="سرویس Workspace:" Foreground="#A9A39A" FontSize="11" Margin="0,0,5,0" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtCoworkState" FlowDirection="LeftToRight" Text="..." FontSize="11.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Border>

                            <!-- Running pill -->
                            <Border x:Name="PillRunning" Background="#14FFFFFF" BorderBrush="#1CFFFFFF" BorderThickness="1" CornerRadius="8" Padding="10,4" Margin="0,0,8,0">
                                <StackPanel Orientation="Horizontal">
                                    <Ellipse x:Name="DotRunning" Width="7" Height="7" Fill="#A9A39A" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                    <TextBlock Text="اجرا:" Foreground="#A9A39A" FontSize="11" Margin="0,0,5,0" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtRunningState" Text="..." FontSize="11.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Border>

                            <!-- Admin pill -->
                            <Border Background="#10FFFFFF" BorderBrush="#18FFFFFF" BorderThickness="1" CornerRadius="8" Padding="9,4">
                                <StackPanel Orientation="Horizontal">
                                    <TextBlock Text="سطح:" Foreground="#726D65" FontSize="11" Margin="0,0,5,0" VerticalAlignment="Center"/>
                                    <TextBlock x:Name="TxtAdminState" FlowDirection="LeftToRight" Text="..." FontSize="11" FontWeight="Medium" VerticalAlignment="Center"/>
                                </StackPanel>
                            </Border>
                        </WrapPanel>
                    </Grid>
                </Border>

                <!-- Row 2: Two-Column Body (Settings 52% | Scrollable Live Preview 48%) -->
                <Grid Grid.Row="2" Margin="0,0,0,12">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="1.08*"/>
                        <ColumnDefinition Width="12"/>
                        <ColumnDefinition Width="0.92*"/>
                    </Grid.ColumnDefinitions>

                    <!-- Right Column: Typography & Behavior Settings (Zero scroll at default height; slim auto-scroll if drawer opens) -->
                    <Border Grid.Column="0" Style="{StaticResource GlassCard}" Padding="8,10">
                        <ScrollViewer x:Name="SettingsScrollViewer" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="8,2">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>

                            <!-- Header -->
                            <Grid Grid.Row="0" Margin="0,0,0,5">
                                <TextBlock Text="تایپوگرافی و قلم فارسی" FontWeight="SemiBold" FontSize="13.5" VerticalAlignment="Center"/>
                                <Button x:Name="BtnResetSettings" Style="{StaticResource GhostLinkBtn}" Content="بازنشانی پیش‌فرض" HorizontalAlignment="Right"/>
                            </Grid>

                            <!-- Slider 1: Font Scale -->
                            <StackPanel Grid.Row="1" Margin="0,0,0,5">
                                <Grid Margin="0,0,0,2">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="اندازه فونت متن" FontSize="12" Foreground="#DCD8CF" VerticalAlignment="Center"/>
                                    <Border Grid.Column="1" Style="{StaticResource ValuePillBorder}">
                                        <TextBlock x:Name="TxtScaleVal" FlowDirection="LeftToRight" Text="100%" Foreground="#D97757" FontWeight="SemiBold" FontSize="11.5"/>
                                    </Border>
                                </Grid>
                                <Slider x:Name="SldScale" Style="{StaticResource GlassSlider}" Minimum="85" Maximum="135" TickFrequency="5" IsSnapToTickEnabled="True" Value="100"/>
                            </StackPanel>

                            <!-- Slider 2: Font Weight -->
                            <StackPanel Grid.Row="2" Margin="0,0,0,5">
                                <Grid Margin="0,0,0,2">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="ضخامت قلم فارسی" FontSize="12" Foreground="#DCD8CF" VerticalAlignment="Center"/>
                                    <Border Grid.Column="1" Style="{StaticResource ValuePillBorder}">
                                        <StackPanel Orientation="Horizontal">
                                            <TextBlock x:Name="TxtWeightDesc" Text="عادی" Foreground="#A9A39A" FontSize="11" VerticalAlignment="Center" Margin="0,0,6,0"/>
                                            <TextBlock x:Name="TxtWeightVal" FlowDirection="LeftToRight" Text="400" Foreground="#D97757" FontWeight="SemiBold" FontSize="11.5" VerticalAlignment="Center"/>
                                        </StackPanel>
                                    </Border>
                                </Grid>
                                <Slider x:Name="SldWeight" Style="{StaticResource GlassSlider}" Minimum="300" Maximum="700" TickFrequency="100" SmallChange="100" LargeChange="100" IsSnapToTickEnabled="True" Value="400"/>
                            </StackPanel>

                            <!-- Slider 3: Line Height -->
                            <StackPanel Grid.Row="3" Margin="0,0,0,6">
                                <Grid Margin="0,0,0,2">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="فاصله بین خطوط" FontSize="12" Foreground="#DCD8CF" VerticalAlignment="Center"/>
                                    <Border Grid.Column="1" Style="{StaticResource ValuePillBorder}">
                                        <TextBlock x:Name="TxtLineHeightVal" FlowDirection="LeftToRight" Text="1.70×" Foreground="#D97757" FontWeight="SemiBold" FontSize="11.5"/>
                                    </Border>
                                </Grid>
                                <Slider x:Name="SldLineHeight" Style="{StaticResource GlassSlider}" Minimum="1.4" Maximum="2.1" TickFrequency="0.05" SmallChange="0.05" LargeChange="0.1" IsSnapToTickEnabled="True" Value="1.7"/>
                            </StackPanel>

                            <!-- Font Preset & Custom Picker -->
                            <StackPanel Grid.Row="4" Margin="0,0,0,6">
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="80"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="فونت فارسی:" FontSize="12" Foreground="#DCD8CF" VerticalAlignment="Center"/>
                                    <ComboBox x:Name="CmbFontPreset" Grid.Column="1" Style="{StaticResource GlassComboBox}">
                                        <ComboBoxItem Tag="vazirmatn" Content="وزیرمتن (Vazirmatn — آفلاین پیش‌فرض)"/>
                                        <ComboBoxItem Tag="iranyekan" Content="ایران‌یکان (IRANYekan — ۸ وزن آفلاین)"/>
                                        <ComboBoxItem Tag="custom" Content="فونت دلخواه از سیستم..."/>
                                    </ComboBox>
                                    <Button x:Name="BtnPickFont" Grid.Column="2" Style="{StaticResource SecondaryGlassBtn}" Content="انتخاب فایل..." Padding="10,6" Margin="6,0,0,0"/>
                                </Grid>
                                <Border x:Name="BorderFontDisplay" Visibility="Collapsed" Background="#10FFFFFF" BorderBrush="#1CFFFFFF" BorderThickness="1" CornerRadius="7" Padding="9,3" Margin="0,4,0,0">
                                    <TextBlock x:Name="TxtFontDisplay" Text="وزیرمتن (Vazirmatn) • Variable (100–900) • آفلاین داخلی" Foreground="#A9A39A" FontSize="10.5" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
                                </Border>
                            </StackPanel>

                            <!-- Code Block Font Preset, Custom Picker, Scale & Ligatures -->
                            <StackPanel Grid.Row="5" Margin="0,0,0,6">
                                <Grid Margin="0,0,0,5">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="80"/>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBlock Grid.Column="0" Text="فونت کد:" FontSize="12" Foreground="#DCD8CF" VerticalAlignment="Center"/>
                                    <ComboBox x:Name="CmbCodeFontPreset" Grid.Column="1" Style="{StaticResource GlassComboBox}">
                                        <ComboBoxItem Tag="jetbrains" Content="JetBrains Mono (آفلاین — پیشنهادی)"/>
                                        <ComboBoxItem Tag="cascadia" Content="Cascadia Code (فونت مدرن ویندوز ۱۱)"/>
                                        <ComboBoxItem Tag="default" Content="پیش‌فرض کلاد دسکتاپ"/>
                                        <ComboBoxItem Tag="custom" Content="انتخاب فایل فونت کد از سیستم..."/>
                                    </ComboBox>
                                    <Button x:Name="BtnPickCodeFont" Grid.Column="2" Style="{StaticResource SecondaryGlassBtn}" Content="انتخاب فایل..." Padding="10,6" Margin="6,0,0,0"/>
                                </Grid>
                                <Border x:Name="BorderCodeFontDisplay" Visibility="Collapsed" Background="#10FFFFFF" BorderBrush="#1CFFFFFF" BorderThickness="1" CornerRadius="7" Padding="9,3" Margin="0,0,0,5">
                                    <TextBlock x:Name="TxtCodeFontDisplay" Text="JetBrains Mono Variable (100–800) + ClaudeRTL-CodeFa • آفلاین داخلی" Foreground="#A9A39A" FontSize="10.5" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
                                </Border>
                                <Grid>
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="0.82*"/>
                                        <ColumnDefinition Width="12"/>
                                        <ColumnDefinition Width="1.18*"/>
                                    </Grid.ColumnDefinitions>
                                    <StackPanel Grid.Column="0" VerticalAlignment="Center">
                                        <Grid Margin="0,0,0,1">
                                            <Grid.ColumnDefinitions>
                                                <ColumnDefinition Width="*"/>
                                                <ColumnDefinition Width="Auto"/>
                                            </Grid.ColumnDefinitions>
                                            <TextBlock Grid.Column="0" Text="اندازه فونت کد" FontSize="11.5" Foreground="#DCD8CF" VerticalAlignment="Center"/>
                                            <Border Grid.Column="1" Style="{StaticResource ValuePillBorder}" Padding="7,1">
                                                <TextBlock x:Name="TxtCodeScaleVal" FlowDirection="LeftToRight" Text="100%" Foreground="#D97757" FontWeight="SemiBold" FontSize="11"/>
                                            </Border>
                                        </Grid>
                                        <Slider x:Name="SldCodeScale" Style="{StaticResource GlassSlider}" Minimum="90" Maximum="125" TickFrequency="5" IsSnapToTickEnabled="True" Value="100"/>
                                    </StackPanel>
                                    <CheckBox x:Name="ChkCodeLigatures" Grid.Column="2" Style="{StaticResource GlassToggleSwitch}" IsChecked="True" VerticalAlignment="Center">
                                        <StackPanel>
                                            <TextBlock Text="اتصال عملگرها (Ligatures)" FontSize="11.5" FontWeight="Medium" Foreground="#F3F1EC"/>
                                            <TextBlock FlowDirection="LeftToRight" HorizontalAlignment="Left" Text="=&gt;  !==  &lt;=  -&gt;" FontSize="10" Foreground="#8A847B"/>
                                        </StackPanel>
                                    </CheckBox>
                                </Grid>
                            </StackPanel>

                            <Border Grid.Row="6" Height="1" Background="#16FFFFFF" Margin="0,0,0,7"/>

                            <!-- Toggles -->
                            <StackPanel Grid.Row="7" VerticalAlignment="Top">
                                <TextBlock Text="رفتار و همگام‌سازی" FontWeight="SemiBold" FontSize="13" Margin="0,0,0,6"/>

                                <CheckBox x:Name="ChkEnableRtl" Style="{StaticResource GlassToggleSwitch}" IsChecked="True" Margin="0,0,0,6">
                                    <StackPanel>
                                        <TextBlock Text="راست‌چین هوشمند فارسی و BiDi" FontSize="12" FontWeight="Medium" Foreground="#F3F1EC"/>
                                        <TextBlock Text="تشخیص جهت جملات ترکیبی، جداول و ایزوله‌سازی کدها" FontSize="10.5" Foreground="#8A847B" Margin="0,1,0,0"/>
                                    </StackPanel>
                                </CheckBox>

                                <CheckBox x:Name="ChkSyncCowork" Style="{StaticResource GlassToggleSwitch}" IsChecked="True" Margin="0,0,0,6">
                                    <StackPanel>
                                        <TextBlock Text="همگام‌سازی سرویس Workspace" FontSize="12" FontWeight="Medium" Foreground="#F3F1EC"/>
                                        <TextBlock Text="امضای هماهنگ cowork-svc.exe برای رفع خطای RPC pipe closed" FontSize="10.5" Foreground="#8A847B" Margin="0,1,0,0"/>
                                    </StackPanel>
                                </CheckBox>

                                <CheckBox x:Name="ChkQuickEntry" Style="{StaticResource GlassToggleSwitch}" IsChecked="False">
                                    <StackPanel>
                                        <TextBlock Text="اعمال روی پنجره Quick Entry" FontSize="12" FontWeight="Medium" Foreground="#F3F1EC"/>
                                        <TextBlock Text="راست‌چین‌سازی پنجره ورود سریع کلاد (اختیاری)" FontSize="10.5" Foreground="#8A847B" Margin="0,1,0,0"/>
                                    </StackPanel>
                                </CheckBox>
                            </StackPanel>
                        </Grid>
                        </ScrollViewer>
                    </Border>

                    <!-- Left Column: Claude-Native Mini-Chat Live Preview (Scrollable so 135% + 2.10 never clips) -->
                    <Border Grid.Column="2" Style="{StaticResource GlassCard}" BorderBrush="{StaticResource WarmCardBorder}" Padding="14,13">
                        <Grid>
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="*"/>
                            </Grid.RowDefinitions>

                            <Grid Grid.Row="0" Margin="0,0,0,8">
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                </Grid.RowDefinitions>
                                <TextBlock Grid.Row="0" Text="پیش‌نمایش زنده در کلاد" FontWeight="SemiBold" FontSize="13.5" VerticalAlignment="Center"/>
                                <Border Grid.Row="0" HorizontalAlignment="Right" Background="#18D97757" BorderBrush="#38D97757" BorderThickness="1" CornerRadius="7" Padding="8,2">
                                    <TextBlock x:Name="TxtPreviewBadge" FlowDirection="LeftToRight" Text="Live Preview • Vazirmatn / JetBrains Mono" FontSize="10.5" FontWeight="SemiBold" Foreground="#D97757"/>
                                </Border>
                                <TextBlock x:Name="TxtPreviewNote" Grid.Row="1" Text="" Foreground="#8A847B" FontSize="10.5" Margin="0,4,0,0" Visibility="Collapsed" TextWrapping="Wrap"/>
                            </Grid>

                            <Border Grid.Row="1" Background="#AA151412" BorderBrush="#1CFFFFFF" BorderThickness="1" CornerRadius="12" Padding="4">
                                <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Padding="10,10">
                                    <StackPanel>
                                        <!-- Simulated User Message Bubble -->
                                        <Border Background="#282622" BorderBrush="#18FFFFFF" BorderThickness="1" CornerRadius="12"
                                                Padding="12,8" HorizontalAlignment="Left" Margin="0,0,0,12" MaxWidth="360">
                                            <TextBlock x:Name="PreviewUserText" TextWrapping="Wrap" Foreground="#F3F1EC" FontSize="12.5"
                                                       Text="۱. وضعیت API کلاد دسکتاپ و نسخه v2.4.1 را بررسی کن."/>
                                        </Border>

                                        <!-- Simulated Assistant Message -->
                                        <Border Background="Transparent" Padding="2,0">
                                            <StackPanel>
                                                <TextBlock x:Name="PreviewFaText" TextWrapping="Wrap" Margin="0,0,0,10" Foreground="#EDEBE5">
                                                    <Run Text="API تارس روی حالت دولوپر مود فعال است و تنظیمات فونت "/>
                                                    <Run x:Name="PreviewFaFontRun" Text="وزیرمتن"/>
                                                    <Run Text=" از "/>
                                                    <Run Text="config.json" FontFamily="Consolas" Foreground="#E5A94C"/>
                                                    <Run Text=" با ایزوله‌سازی کامل کدها و فرمول‌ها اعمال می‌شود."/>
                                                </TextBlock>

                                                <TextBlock x:Name="PreviewEnText" FlowDirection="LeftToRight" TextAlignment="Left" TextWrapping="Wrap" Foreground="#A9A39A" Margin="0,0,0,10"
                                                           Text="This English paragraph stays purely left-aligned while preserving its native monospace and sans typography."/>

                                                <!-- Realistic 3-line Code Block Preview (Ligatures + Persian Comment + Persian String) -->
                                                <Border Background="#11100E" BorderBrush="#26FFFFFF" BorderThickness="1" CornerRadius="9" Padding="11,9" FlowDirection="LeftToRight">
                                                    <StackPanel>
                                                        <DockPanel Margin="0,0,0,5">
                                                            <TextBlock x:Name="PreviewCodeHeader" Text="typescript • JetBrains Mono" FontSize="10" Foreground="#726D65" VerticalAlignment="Center"/>
                                                        </DockPanel>
                                                        <TextBlock x:Name="PreviewCodeBlock" FontFamily="Consolas" FontSize="11.8" TextWrapping="Wrap"
                                                                   Typography.StandardLigatures="True" Typography.ContextualLigatures="True" Typography.ContextualAlternates="True">
                                                            <Run Text="// کامنت فارسی خوانا و هم‌قد در بلوک کد" Foreground="#7A9E7E"/><LineBreak/>
                                                            <Run Text="const" Foreground="#D97757"/><Run Text=" sync = (" Foreground="#EDEBE5"/><Run Text="cfg" Foreground="#8BB8E8"/><Run Text=") =&gt; cfg.rtl !== false &amp;&amp; " Foreground="#EDEBE5"/><Run Text="&quot;پشتیبانی کامل&quot;" Foreground="#E5A94C"/><Run Text=";" Foreground="#EDEBE5"/><LineBreak/>
                                                            <Run Text="return" Foreground="#D97757"/><Run x:Name="PreviewCodeLineTail" Text=" &quot;JetBrains Mono :: RTL&quot;;" Foreground="#8BB8E8"/>
                                                        </TextBlock>
                                                    </StackPanel>
                                                </Border>
                                            </StackPanel>
                                        </Border>
                                    </StackPanel>
                                </ScrollViewer>
                            </Border>
                        </Grid>
                    </Border>
                </Grid>

                <!-- Row 3: Primary Action Bar + Progress + Log Drawer Toggle -->
                <Border Grid.Row="3" Style="{StaticResource GlassCard}" Padding="14,10">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>

                        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                            <Button x:Name="BtnApply" Style="{StaticResource PrimaryTerracottaBtn}" Content="اعمال / به‌روزرسانی پچ" Margin="0,0,8,0"/>
                            <Button x:Name="BtnDryRun" Style="{StaticResource SecondaryGlassBtn}" Content="تست امن (Dry-Run)" Padding="14,9" Margin="0,0,8,0"/>
                            <Button x:Name="BtnRestore" Style="{StaticResource RoseGlassBtn}" Content="بازگردانی کامل (Restore)"/>
                        </StackPanel>

                        <Grid Grid.Column="1" Margin="14,0" VerticalAlignment="Center">
                            <Grid.RowDefinitions>
                                <RowDefinition Height="Auto"/>
                                <RowDefinition Height="Auto"/>
                            </Grid.RowDefinitions>
                            <TextBlock x:Name="TxtFooterStatus" Grid.Row="0" Text="آماده برای اعمال تغییرات" Foreground="#A9A39A" FontSize="11.5" TextTrimming="CharacterEllipsis"/>
                            <ProgressBar x:Name="ProgBusy" Grid.Row="1" Style="{StaticResource SlimProgressBar}" IsIndeterminate="True" Visibility="Collapsed" Margin="0,6,0,0"/>
                        </Grid>

                        <ToggleButton x:Name="BtnToggleLog" Grid.Column="2" Style="{StaticResource LogDrawerToggleStyle}" Content="گزارش فنی ▾" VerticalAlignment="Center"/>
                    </Grid>
                </Border>

                <!-- Row 4: Collapsible Technical Log Drawer (Collapsed by default, auto-expands on errors) -->
                <Border x:Name="LogDrawer" Grid.Row="4" Style="{StaticResource GlassCard}" Visibility="Collapsed" Margin="0,10,0,0" Padding="10,8" Height="155">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>
                        <Grid Grid.Row="0" Margin="2,0,2,6">
                            <TextBlock Text="گزارش فنی عملیات" Foreground="#A9A39A" FontSize="11" FontWeight="SemiBold" VerticalAlignment="Center"/>
                            <Button x:Name="BtnClearLog" Style="{StaticResource GhostLinkBtn}" Content="پاک کردن" HorizontalAlignment="Right" Padding="7,2" FontSize="10.5"/>
                        </Grid>
                        <Border Grid.Row="1" Background="#CC11100E" BorderBrush="#1CFFFFFF" BorderThickness="1" CornerRadius="9" Padding="4">
                            <RichTextBox x:Name="TxtLog" IsReadOnly="True" IsUndoEnabled="False"
                                         Background="Transparent" BorderThickness="0"
                                         Foreground="#D6D2CA" FontSize="11.5"
                                         VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                                <FlowDocument LineHeight="19" PagePadding="6,4"/>
                            </RichTextBox>
                        </Border>
                    </Grid>
                </Border>
            </Grid>
        </Grid>
    </Border>
</Window>
'@
    return $template.Replace('__UI_FONT__', $safeFont)
}

function Test-ClaudeRtlXamlLoad {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Initialize-ClaudeRtlDwmHelper
    $font = Resolve-ClaudeRtlUiFontFamily -ScriptRoot (Split-Path $PSScriptRoot -Parent)
    $xaml = Get-ClaudeRtlMainWindowXaml -UiFontFamily $font
    [xml]$doc = $xaml
    $reader = New-Object System.Xml.XmlNodeReader($doc)
    $win = [System.Windows.Markup.XamlReader]::Load($reader)
    if ($null -eq $win) { throw 'XamlReader::Load returned null.' }
    $win.Close()
    return $true
}

function Show-ClaudeRtlGui {
    param(
        [Parameter(Mandatory = $true)][string]$ScriptRoot,
        [string]$MainScriptPath = '',
        [switch]$TestInitOnly,
        [string]$TestFontPreset = '',
        [string]$TestCodeFontPreset = ''
    )

    if (-not $MainScriptPath) {
        $MainScriptPath = Join-Path $ScriptRoot 'Invoke-ClaudeRTL.ps1'
    }

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
    Initialize-ClaudeRtlDwmHelper

    $logsDir = Join-Path $ScriptRoot 'logs'
    if (-not (Test-Path -LiteralPath $logsDir)) {
        New-Item -ItemType Directory -Path $logsDir -Force | Out-Null
    }

    try {
        $uiFont = Resolve-ClaudeRtlUiFontFamily -ScriptRoot $ScriptRoot
        $xamlStr = Get-ClaudeRtlMainWindowXaml -UiFontFamily $uiFont
        [xml]$xmlDoc = $xamlStr
        $reader = New-Object System.Xml.XmlNodeReader($xmlDoc)
        $window = [System.Windows.Markup.XamlReader]::Load($reader)

        # Bind named UI elements
        $rootShell     = $window.FindName('RootShellBorder')
        $btnWinMin     = $window.FindName('BtnWinMin')
        $btnWinClose   = $window.FindName('BtnWinClose')

        $cmbInst       = $window.FindName('CmbInstallations')
        $txtInstInfo   = $window.FindName('TxtInstallInfo')
        $txtPatchState = $window.FindName('TxtPatchState')
        $txtBackup     = $window.FindName('TxtBackupState')
        $txtCowork     = $window.FindName('TxtCoworkState')
        $txtRunning    = $window.FindName('TxtRunningState')
        $txtAdmin      = $window.FindName('TxtAdminState')
        $dotPatch      = $window.FindName('DotPatch')
        $dotBackup     = $window.FindName('DotBackup')
        $dotCowork     = $window.FindName('DotCowork')
        $dotRunning    = $window.FindName('DotRunning')
        $pillPatch     = $window.FindName('PillPatch')
        $pillBackup    = $window.FindName('PillBackup')
        $pillCowork    = $window.FindName('PillCowork')
        $pillRunning   = $window.FindName('PillRunning')

        $btnCloseClaude  = $window.FindName('BtnCloseClaude')
        $btnLaunchClaude = $window.FindName('BtnLaunchClaude')
        $btnRefresh      = $window.FindName('BtnRefresh')

        $sldScale      = $window.FindName('SldScale')
        $txtScaleVal   = $window.FindName('TxtScaleVal')
        $sldWeight     = $window.FindName('SldWeight')
        $txtWeightVal  = $window.FindName('TxtWeightVal')
        $txtWeightDesc = $window.FindName('TxtWeightDesc')
        $sldLH         = $window.FindName('SldLineHeight')
        $txtLHVal      = $window.FindName('TxtLineHeightVal')
        $borderFontDisp    = $window.FindName('BorderFontDisplay')
        $txtFontDisp       = $window.FindName('TxtFontDisplay')
        $cmbFontPreset     = $window.FindName('CmbFontPreset')
        $btnPickFont       = $window.FindName('BtnPickFont')
        $cmbCodeFontPreset = $window.FindName('CmbCodeFontPreset')
        $btnPickCodeFont   = $window.FindName('BtnPickCodeFont')
        $borderCodeDisp    = $window.FindName('BorderCodeFontDisplay')
        $txtCodeFontDisp   = $window.FindName('TxtCodeFontDisplay')
        $sldCodeScale      = $window.FindName('SldCodeScale')
        $txtCodeScaleVal   = $window.FindName('TxtCodeScaleVal')
        $chkCodeLigatures  = $window.FindName('ChkCodeLigatures')
        $chkEnableRtl      = $window.FindName('ChkEnableRtl')
        $chkSyncCowork     = $window.FindName('ChkSyncCowork')
        $chkQuickEntry     = $window.FindName('ChkQuickEntry')
        $btnResetSet       = $window.FindName('BtnResetSettings')

        $prevUser          = $window.FindName('PreviewUserText')
        $prevFa            = $window.FindName('PreviewFaText')
        $prevFaFontRun     = $window.FindName('PreviewFaFontRun')
        $prevCodeHeader    = $window.FindName('PreviewCodeHeader')
        $prevCodeBlock     = $window.FindName('PreviewCodeBlock')
        $prevCodeLineTail  = $window.FindName('PreviewCodeLineTail')
        $prevBadge         = $window.FindName('TxtPreviewBadge')
        $prevNote          = $window.FindName('TxtPreviewNote')
        $prevEn            = $window.FindName('PreviewEnText')
        $settingsScroll    = $window.FindName('SettingsScrollViewer')

        $btnApply      = $window.FindName('BtnApply')
        $btnRestore    = $window.FindName('BtnRestore')
        $btnDryRun     = $window.FindName('BtnDryRun')
        $txtFooterStat = $window.FindName('TxtFooterStatus')
        $progBusy      = $window.FindName('ProgBusy')
        $btnToggleLog  = $window.FindName('BtnToggleLog')
        $btnClearLog   = $window.FindName('BtnClearLog')
        $logDrawer     = $window.FindName('LogDrawer')
        $txtLog        = $window.FindName('TxtLog')

        $backupsRoot = Join-Path $ScriptRoot 'backups'
        $hasBuiltInIranYekan = Test-BuiltInIranYekanAvailable -PayloadDir (Join-Path $ScriptRoot 'lib\payload')

        for ($i = 0; $i -lt $cmbFontPreset.Items.Count; $i++) {
            $fi = $cmbFontPreset.Items[$i]
            if ([string]$fi.Tag -eq 'iranyekan' -and -not $hasBuiltInIranYekan) {
                $fi.Content = 'ایران‌یکان (نیازمند فایل با لایسنس شخصی ← فونت دلخواه)'
            }
        }

        $state = [hashtable]::Synchronized(@{
            Installs           = @()
            SelectedIndex      = 0
            FontPreset         = 'vazirmatn'
            CustomFontPath     = ''
            CustomFontName     = ''
            CodeFontPreset     = 'jetbrains'
            CustomCodeFontPath = ''
            CustomCodeFontName = ''
            IsBusy           = $false
            SuppressUiEvents = $true
            LogQueue         = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]')
            ActiveTask       = $null
            OpLogFile        = ''
            OpLogOffset      = 0
            ElevatedProc     = $null
            BackdropActive   = $false
        })

        $brushConverter = New-Object System.Windows.Media.BrushConverter
        $toBrush = {
            param([string]$Hex)
            return $brushConverter.ConvertFromString($Hex)
        }

        $setPillVisual = {
            param($Dot, $Pill, $Txt, [string]$Tone)
            switch ($Tone) {
                'ok' {
                    $Dot.Fill = & $toBrush '#5EC28E'
                    $Txt.Foreground = & $toBrush '#B8E8CE'
                    $Pill.Background = & $toBrush '#185EC28E'
                    $Pill.BorderBrush = & $toBrush '#385EC28E'
                }
                'warn' {
                    $Dot.Fill = & $toBrush '#E5A94C'
                    $Txt.Foreground = & $toBrush '#F5D69B'
                    $Pill.Background = & $toBrush '#18E5A94C'
                    $Pill.BorderBrush = & $toBrush '#38E5A94C'
                }
                'err' {
                    $Dot.Fill = & $toBrush '#E06C6C'
                    $Txt.Foreground = & $toBrush '#F3B6B6'
                    $Pill.Background = & $toBrush '#18E06C6C'
                    $Pill.BorderBrush = & $toBrush '#38E06C6C'
                }
                default {
                    $Dot.Fill = & $toBrush '#A9A39A'
                    $Txt.Foreground = & $toBrush '#ECEAE4'
                    $Pill.Background = & $toBrush '#14FFFFFF'
                    $Pill.BorderBrush = & $toBrush '#1CFFFFFF'
                }
            }
        }

        $openLogDrawer = {
            if ($logDrawer.Visibility -ne [System.Windows.Visibility]::Visible) {
                $logDrawer.Visibility = [System.Windows.Visibility]::Visible
                $btnToggleLog.IsChecked = $true
                $btnToggleLog.Content = 'گزارش فنی ▴'
            }
        }

        $appendLog = {
            param([string]$Line)
            if ($null -eq $Line) { return }
            $para = New-Object System.Windows.Documents.Paragraph
            $para.Margin = New-Object System.Windows.Thickness(0, 1, 0, 2)
            $run = New-Object System.Windows.Documents.Run($Line)

            if ($Line -match '\[ERROR\]|FAILED') {
                $run.Foreground = & $toBrush '#E06C6C'
                $txtFooterStat.Text = $Line
                $txtFooterStat.Foreground = & $toBrush '#F3B6B6'
                & $openLogDrawer
            } elseif ($Line -match '\[OK\]') {
                $run.Foreground = & $toBrush '#5EC28E'
                $txtFooterStat.Text = $Line
                $txtFooterStat.Foreground = & $toBrush '#B8E8CE'
            } elseif ($Line -match '\[WARN\]') {
                $run.Foreground = & $toBrush '#E5A94C'
                $txtFooterStat.Text = $Line
                $txtFooterStat.Foreground = & $toBrush '#F5D69B'
            } elseif ($Line -match '\[INFO\]') {
                $run.Foreground = & $toBrush '#9DC0EA'
                $txtFooterStat.Text = $Line
                $txtFooterStat.Foreground = & $toBrush '#C9C4BA'
            } else {
                $run.Foreground = & $toBrush '#D6D2CA'
            }

            $para.Inlines.Add($run)
            $txtLog.Document.Blocks.Add($para)
            $txtLog.ScrollToEnd()
        }

        $getWeightDesc = {
            param([int]$w)
            switch ($w) {
                300 { return 'نازک' }
                400 { return 'عادی' }
                500 { return 'متوسط' }
                600 { return 'نیمه‌بولد' }
                700 { return 'بولد' }
                default { return "$w" }
            }
        }

        $getFontWeightEnum = {
            param([int]$w)
            switch ($w) {
                300 { return [System.Windows.FontWeights]::Light }
                400 { return [System.Windows.FontWeights]::Normal }
                500 { return [System.Windows.FontWeights]::Medium }
                600 { return [System.Windows.FontWeights]::SemiBold }
                700 { return [System.Windows.FontWeights]::Bold }
                default { return [System.Windows.FontWeights]::Normal }
            }
        }

        $selectComboByTag = {
            param($Combo, [string]$PresetTag)
            $idx = 0
            for ($i = 0; $i -lt $Combo.Items.Count; $i++) {
                if ([string]$Combo.Items[$i].Tag -eq $PresetTag) {
                    $idx = $i
                    break
                }
            }
            $Combo.SelectedIndex = $idx
        }

        $updateFontSummaryDisplay = {
            switch ($state.FontPreset) {
                'iranyekan' {
                    if ($hasBuiltInIranYekan) {
                        $txtFontDisp.Text = 'ایران‌یکان (IRANYekan) • ۸ وزن مجزا (100–950) • آفلاین داخلی'
                    } else {
                        $txtFontDisp.Text = 'وزیرمتن (Vazirmatn) • جایگزین خودکار (فایل‌های ایران‌یکان موجود نیستند)'
                    }
                    $borderFontDisp.Visibility = [System.Windows.Visibility]::Collapsed
                }
                'custom' {
                    $borderFontDisp.Visibility = [System.Windows.Visibility]::Visible
                    if ($state.CustomFontPath -and (Test-Path -LiteralPath $state.CustomFontPath)) {
                        $txtFontDisp.Text = "$($state.CustomFontName) • $($state.CustomFontPath)"
                    } else {
                        $txtFontDisp.Text = 'فایلی انتخاب نشده؛ روی «انتخاب فایل...» کلیک کنید'
                    }
                }
                default {
                    $txtFontDisp.Text = 'وزیرمتن (Vazirmatn) • Variable (100–900) • آفلاین داخلی'
                    $borderFontDisp.Visibility = [System.Windows.Visibility]::Collapsed
                }
            }

            $cInfo = Resolve-ClaudeRtlPreviewCodeFontInfo -ScriptRoot $ScriptRoot -CodePreset $state.CodeFontPreset -CustomCodeFontPath $state.CustomCodeFontPath -CustomCodeFontName $state.CustomCodeFontName
            if ($state.CodeFontPreset -eq 'custom') {
                $borderCodeDisp.Visibility = [System.Windows.Visibility]::Visible
                if (-not $state.CustomCodeFontPath -or -not (Test-Path -LiteralPath $state.CustomCodeFontPath)) {
                    $txtCodeFontDisp.Text = 'فایل فونت کد انتخاب نشده؛ روی «انتخاب فایل...» کلیک کنید'
                } else {
                    $txtCodeFontDisp.Text = $cInfo.ShortSummary
                }
            } else {
                $txtCodeFontDisp.Text = $cInfo.ShortSummary
                $borderCodeDisp.Visibility = [System.Windows.Visibility]::Collapsed
            }
        }

        $updatePreviewAndLabels = {
            $sc  = [int][Math]::Round($sldScale.Value)
            $wt  = [int][Math]::Round($sldWeight.Value / 100.0) * 100
            $lh  = [Math]::Round($sldLH.Value, 2)
            $csc = [int][Math]::Round($sldCodeScale.Value)
            $lig = [bool]$chkCodeLigatures.IsChecked

            $txtScaleVal.Text = "$sc%"
            $txtWeightVal.Text = "$wt"
            $txtWeightDesc.Text = (& $getWeightDesc $wt)
            $txtLHVal.Text = ($lh.ToString('0.00', [System.Globalization.CultureInfo]::InvariantCulture) + '×')
            $txtCodeScaleVal.Text = "$csc%"

            $px = 13.0 * ($sc / 100.0)
            $fw = & $getFontWeightEnum $wt

            $pvInfo = Resolve-ClaudeRtlPreviewFontInfo -ScriptRoot $ScriptRoot -Preset $state.FontPreset -CustomFontPath $state.CustomFontPath -CustomFontName $state.CustomFontName -UiFontFamily $uiFont
            $pvCodeInfo = Resolve-ClaudeRtlPreviewCodeFontInfo -ScriptRoot $ScriptRoot -CodePreset $state.CodeFontPreset -CustomCodeFontPath $state.CustomCodeFontPath -CustomCodeFontName $state.CustomCodeFontName

            $pvFontObj = New-Object System.Windows.Media.FontFamily($pvInfo.FontFamily)
            $prevUser.FontFamily = $pvFontObj
            $prevFa.FontFamily = $pvFontObj
            $prevBadge.Text = "Live Preview • $($pvInfo.SentenceFontLabel) + $($pvCodeInfo.DisplayLabel)"
            $prevFaFontRun.Text = $pvInfo.SentenceFontLabel
            $prevCodeHeader.Text = "typescript • $($pvCodeInfo.DisplayLabel) ($csc%)"

            $combinedCodeFont = if ($pvInfo.HasTruePreviewFont) { "$($pvCodeInfo.FontFamily), $($pvInfo.FontFamily)" } else { "$($pvCodeInfo.FontFamily), $uiFont" }
            $prevCodeBlock.FontFamily = New-Object System.Windows.Media.FontFamily($combinedCodeFont)
            $cPx = 11.8 * ($csc / 100.0)
            $prevCodeBlock.FontSize = $cPx
            $prevCodeBlock.LineHeight = $cPx * 1.6
            [System.Windows.Documents.Typography]::SetStandardLigatures($prevCodeBlock, $lig)
            [System.Windows.Documents.Typography]::SetContextualLigatures($prevCodeBlock, $lig)
            [System.Windows.Documents.Typography]::SetContextualAlternates($prevCodeBlock, $lig)
            $prevCodeLineTail.Text = (' "' + $pvCodeInfo.DisplayLabel + ' :: ' + $pvInfo.CodeFontName + '";')

            if ($pvInfo.NoteText) {
                $prevNote.Text = $pvInfo.NoteText
                $prevNote.Visibility = [System.Windows.Visibility]::Visible
            } else {
                $prevNote.Text = ''
                $prevNote.Visibility = [System.Windows.Visibility]::Collapsed
            }

            foreach ($tb in @($prevUser, $prevFa, $prevEn)) {
                $tb.FontSize = $px
                $tb.FontWeight = $fw
                $tb.LineHeight = $px * $lh
            }

            if ($chkEnableRtl.IsChecked) {
                $prevUser.FlowDirection = [System.Windows.FlowDirection]::RightToLeft
                $prevUser.TextAlignment = [System.Windows.TextAlignment]::Right
                $prevFa.FlowDirection = [System.Windows.FlowDirection]::RightToLeft
                $prevFa.TextAlignment = [System.Windows.TextAlignment]::Right
            } else {
                $prevUser.FlowDirection = [System.Windows.FlowDirection]::LeftToRight
                $prevUser.TextAlignment = [System.Windows.TextAlignment]::Left
                $prevFa.FlowDirection = [System.Windows.FlowDirection]::LeftToRight
                $prevFa.TextAlignment = [System.Windows.TextAlignment]::Left
            }
        }

        $loadSettingsIntoUi = {
            $prevSuppress = $state.SuppressUiEvents
            $state.SuppressUiEvents = $true
            try {
                $cfg = Get-RtlSettings -ScriptRoot $ScriptRoot
                $sldScale.Value = $cfg.fontScale
                $sldWeight.Value = $cfg.fontWeight
                $sldLH.Value = $cfg.lineHeight
                $sldCodeScale.Value = $cfg.codeFontScale
                $chkCodeLigatures.IsChecked = [bool]$cfg.codeLigatures
                $chkEnableRtl.IsChecked = [bool]$cfg.enableRtl
                $chkSyncCowork.IsChecked = [bool]$cfg.syncCoworkService
                $chkQuickEntry.IsChecked = [bool]$cfg.applyQuickEntry
                $state.CustomFontPath = $cfg.customFontPath
                $state.CustomFontName = $cfg.customFontName
                $state.FontPreset = $cfg.fontPreset
                $state.CustomCodeFontPath = $cfg.customCodeFontPath
                $state.CustomCodeFontName = $cfg.customCodeFontName
                $state.CodeFontPreset = $cfg.codeFontPreset
                & $selectComboByTag $cmbFontPreset $state.FontPreset
                & $selectComboByTag $cmbCodeFontPreset $state.CodeFontPreset
                & $updateFontSummaryDisplay
                & $updatePreviewAndLabels
            } finally {
                $state.SuppressUiEvents = $prevSuppress
            }
        }

        $saveUiSettings = {
            $cfg = [PSCustomObject]@{
                fontPreset         = $state.FontPreset
                fontScale          = [int][Math]::Round($sldScale.Value)
                fontWeight         = [int]([Math]::Round($sldWeight.Value / 100.0) * 100)
                lineHeight         = [Math]::Round($sldLH.Value, 2)
                enableRtl          = [bool]$chkEnableRtl.IsChecked
                syncCoworkService  = [bool]$chkSyncCowork.IsChecked
                applyQuickEntry    = [bool]$chkQuickEntry.IsChecked
                customFontPath     = $state.CustomFontPath
                customFontName     = $state.CustomFontName
                codeFontPreset     = $state.CodeFontPreset
                customCodeFontPath = $state.CustomCodeFontPath
                customCodeFontName = $state.CustomCodeFontName
                codeLigatures      = [bool]$chkCodeLigatures.IsChecked
                codeFontScale      = [int][Math]::Round($sldCodeScale.Value)
            }
            Save-RtlSettings -ScriptRoot $ScriptRoot -Settings $cfg
            return $cfg
        }

        $updateSelectedInstallStatus = {
            $installs = @($state.Installs)
            if ($installs.Count -eq 0 -or $state.SelectedIndex -lt 0 -or $state.SelectedIndex -ge $installs.Count) {
                return
            }
            $pkg = $installs[$state.SelectedIndex]
            $txtInstInfo.Text = "$($pkg.InstallType) • $($pkg.Version) (Electron $($pkg.ElectronVersion))"

            try {
                $ps = Test-IsAlreadyPatched -AppAsarPath $pkg.AppAsarPath -ClaudeExePath $pkg.ClaudeExePath -CoworkSvcExePath $pkg.CoworkSvcExePath
                $bakDir = Get-LatestBackupForPackage -BackupsRoot $backupsRoot -BackupKey $pkg.BackupKey
                $bak = if ($bakDir) { Test-BackupIntegrity -BackupDir $bakDir } else { $null }

                $isHealthyPatched = ($ps.InspectOk -and $ps.HasAsarMarker -and $ps.SignatureStatus -eq 'Valid' -and (-not $ps.Inspection.IntegritySlotFound -or $ps.Inspection.IntegrityMatchesHeader))
                if (-not $ps.InspectOk) {
                    $txtPatchState.Text = 'آسیب‌دیده / خالی'
                    & $setPillVisual $dotPatch $pillPatch $txtPatchState 'err'
                } elseif ($ps.IsPatched -and $isHealthyPatched) {
                    $txtPatchState.Text = 'پچ شده (سالم)'
                    & $setPillVisual $dotPatch $pillPatch $txtPatchState 'ok'
                } elseif ($ps.IsPatched) {
                    $txtPatchState.Text = 'نیازمند تکمیل پچ'
                    & $setPillVisual $dotPatch $pillPatch $txtPatchState 'warn'
                } elseif ($bak -and $bak.Valid) {
                    $liveAsarSha = Get-FileSha256Hex -Path $pkg.AppAsarPath
                    if ($bak.Manifest.files.'app.asar'.sha256 -ne $liveAsarSha) {
                        $txtPatchState.Text = 'آپدیت جدید کلاد'
                        & $setPillVisual $dotPatch $pillPatch $txtPatchState 'warn'
                    } else {
                        $txtPatchState.Text = 'اصلی (پچ نشده)'
                        & $setPillVisual $dotPatch $pillPatch $txtPatchState 'neutral'
                    }
                } else {
                    $txtPatchState.Text = 'اصلی (پچ نشده)'
                    & $setPillVisual $dotPatch $pillPatch $txtPatchState 'neutral'
                }

                if ($bak -and $bak.Valid) {
                    $txtBackup.Text = 'SHA-256 معتبر'
                    & $setPillVisual $dotBackup $pillBackup $txtBackup 'ok'
                    $btnRestore.IsEnabled = -not $state.IsBusy
                } elseif ($bak) {
                    $txtBackup.Text = "نامعتبر ($($bak.Reason))"
                    & $setPillVisual $dotBackup $pillBackup $txtBackup 'err'
                    $btnRestore.IsEnabled = $false
                } else {
                    $txtBackup.Text = 'ساخت خودکار در Apply'
                    & $setPillVisual $dotBackup $pillBackup $txtBackup 'neutral'
                    $btnRestore.IsEnabled = $false
                }

                $procStat = Get-ClaudeProcessStatus -InstallLocation $pkg.InstallLocation
                if ($procStat.CoworkServiceExists) {
                    $cwSyncTxt = if ($ps.CoworkSelfSigned) { 'Synced' } else { 'Anthropic' }
                    $txtCowork.Text = "$($procStat.CoworkServiceStatus) • $cwSyncTxt"
                    $cwTone = if ($ps.CoworkSelfSigned -or (-not $ps.IsPatched)) { 'ok' } else { 'warn' }
                    & $setPillVisual $dotCowork $pillCowork $txtCowork $cwTone
                } else {
                    $txtCowork.Text = 'N/A'
                    & $setPillVisual $dotCowork $pillCowork $txtCowork 'neutral'
                }

                $clCount = @($procStat.ClaudeProcesses).Count
                if ($clCount -gt 0) {
                    $txtRunning.Text = "در حال اجرا ($clCount)"
                    & $setPillVisual $dotRunning $pillRunning $txtRunning 'warn'
                    $btnCloseClaude.IsEnabled = -not $state.IsBusy
                } else {
                    $txtRunning.Text = 'بسته است'
                    & $setPillVisual $dotRunning $pillRunning $txtRunning 'ok'
                    $btnCloseClaude.IsEnabled = $false
                }
            } catch {
                & $appendLog "[ERROR] خطا در بررسی وضعیت: $($_.Exception.Message)"
            }
        }

        $refreshStatus = {
            $prevSuppress = $state.SuppressUiEvents
            $state.SuppressUiEvents = $true
            try {
                $isAdmin = Test-IsAdministrator
                $txtAdmin.Text = if ($isAdmin) { 'Administrator' } else { 'Standard (UAC Auto)' }
                $txtAdmin.Foreground = & $toBrush $(if ($isAdmin) { '#5EC28E' } else { '#E5A94C' })

                $installs = @(Get-ClaudeInstallations)
                $state.Installs = $installs

                $prevIdx = $state.SelectedIndex
                $cmbInst.Items.Clear()
                foreach ($inst in $installs) {
                    $null = $cmbInst.Items.Add($inst.DisplayLabel)
                }
                if ($installs.Count -eq 0) {
                    $txtInstInfo.Text = 'Claude Desktop Not Found'
                    $txtPatchState.Text = 'ناموجود'
                    $txtBackup.Text = 'ندارد'
                    $txtCowork.Text = 'N/A'
                    $txtRunning.Text = 'بسته'
                    $btnApply.IsEnabled = $false
                    $btnRestore.IsEnabled = $false
                    $btnDryRun.IsEnabled = $false
                    $btnCloseClaude.IsEnabled = $false
                    return
                }

                $targetIdx = if ($prevIdx -ge 0 -and $prevIdx -lt $installs.Count) { $prevIdx } else { 0 }
                $state.SelectedIndex = $targetIdx
                $cmbInst.SelectedIndex = $targetIdx

                & $updateSelectedInstallStatus
            } finally {
                $state.SuppressUiEvents = $prevSuppress
            }
        }

        $setBusyState = {
            param([bool]$Busy)
            $state.IsBusy = $Busy
            $btnApply.IsEnabled = -not $Busy
            $btnDryRun.IsEnabled = -not $Busy
            $btnRefresh.IsEnabled = -not $Busy
            $cmbInst.IsEnabled = -not $Busy
            $progBusy.Visibility = if ($Busy) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
            if ($Busy) {
                $btnRestore.IsEnabled = $false
                $btnCloseClaude.IsEnabled = $false
            } else {
                & $refreshStatus
            }
        }

        # WindowChrome + Win11 Liquid Glass Backdrop initialization
        $window.Add_SourceInitialized({
            try {
                $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
                $okGlass = [ClaudeRtl.DwmHelper]::ApplyLiquidGlass($hwnd)
                $state.BackdropActive = $okGlass
                if ($okGlass) {
                    $src = [System.Windows.Interop.HwndSource]::FromHwnd($hwnd)
                    if ($null -ne $src -and $null -ne $src.CompositionTarget) {
                        $src.CompositionTarget.BackgroundColor = [System.Windows.Media.Colors]::Transparent
                    }
                    $rootShell.Background = & $toBrush '#BE141311'
                } else {
                    $rootShell.Background = & $toBrush '#FF141311'
                    $rootShell.CornerRadius = New-Object System.Windows.CornerRadius(10)
                }
            } catch {
                $rootShell.Background = & $toBrush '#FF141311'
            }
        })

        $window.Add_StateChanged({
            if ($window.WindowState -eq [System.Windows.WindowState]::Maximized) {
                $rootShell.Padding = New-Object System.Windows.Thickness(7)
            } else {
                $rootShell.Padding = New-Object System.Windows.Thickness(0)
            }
        })

        $btnWinMin.Add_Click({ $window.WindowState = [System.Windows.WindowState]::Minimized })
        $btnWinClose.Add_Click({ $window.Close() })

        $btnToggleLog.Add_Checked({
            $logDrawer.Visibility = [System.Windows.Visibility]::Visible
            $btnToggleLog.Content = 'گزارش فنی ▴'
        })
        $btnToggleLog.Add_Unchecked({
            $logDrawer.Visibility = [System.Windows.Visibility]::Collapsed
            $btnToggleLog.Content = 'گزارش فنی ▾'
        })
        $btnClearLog.Add_Click({
            $txtLog.Document.Blocks.Clear()
            $txtFooterStat.Text = 'گزارش فنی پاک شد'
            $txtFooterStat.Foreground = & $toBrush '#A9A39A'
        })

        # Poll timer streams background/elevated logs cleanly
        $pollTimer = New-Object System.Windows.Threading.DispatcherTimer
        $pollTimer.Interval = [TimeSpan]::FromMilliseconds(100)
        $pollTimer.Add_Tick({
            $line = $null
            while ($state.LogQueue.TryDequeue([ref]$line)) {
                & $appendLog $line
            }

            if ($state.OpLogFile -and (Test-Path -LiteralPath $state.OpLogFile)) {
                try {
                    $fs = New-Object System.IO.FileStream($state.OpLogFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                    try {
                        if ($fs.Length -gt $state.OpLogOffset) {
                            $fs.Seek($state.OpLogOffset, [System.IO.SeekOrigin]::Begin) | Out-Null
                            $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
                            try {
                                $chunk = $sr.ReadToEnd()
                                $state.OpLogOffset = $fs.Position
                                foreach ($l in ($chunk -split "`r?`n")) {
                                    if ($l) { & $appendLog $l }
                                }
                            } finally {
                                $sr.Dispose()
                            }
                        }
                    } finally {
                        $fs.Dispose()
                    }
                } catch {}
            }

            if ($state.ElevatedProc) {
                if ($state.ElevatedProc.HasExited) {
                    $code = $state.ElevatedProc.ExitCode
                    try { $state.ElevatedProc.Dispose() } catch {}
                    $state.ElevatedProc = $null
                    $state.OpLogFile = ''
                    if ($code -eq 0) {
                        & $appendLog '[OK] عملیات با دسترسی مدیر با موفقیت پایان یافت.'
                    } else {
                        & $appendLog "[ERROR] عملیات با کد خطای $code متوقف شد. گزارش فنی را بررسی کنید."
                    }
                    & $setBusyState $false
                }
            } elseif ($state.ActiveTask) {
                if ($state.ActiveTask.AsyncResult.IsCompleted) {
                    try {
                        $outLines = $state.ActiveTask.PowerShell.EndInvoke($state.ActiveTask.AsyncResult)
                        foreach ($ol in $outLines) {
                            if ($null -ne $ol) { & $appendLog ([string]$ol) }
                        }
                        if ($state.ActiveTask.PowerShell.Streams.Error.Count -gt 0) {
                            foreach ($err in $state.ActiveTask.PowerShell.Streams.Error) {
                                & $appendLog "[ERROR] $($err.ToString())"
                            }
                        }
                    } catch {
                        & $appendLog "[ERROR] $($_.Exception.Message)"
                    } finally {
                        $state.ActiveTask.PowerShell.Dispose()
                        $state.ActiveTask.Runspace.Dispose()
                        $state.ActiveTask = $null
                        $state.OpLogFile = ''
                        & $setBusyState $false
                    }
                }
            }
        })
        $pollTimer.Start()

        $startOperation = {
            param([ValidateSet('Apply', 'Restore', 'DryRun')][string]$OpMode)
            if ($state.IsBusy) { return }
            if ($state.Installs.Count -eq 0) { return }

            $pkg = $state.Installs[$state.SelectedIndex]
            $cfg = & $saveUiSettings
            $opLog = Join-Path $logsDir ("claude-rtl-ui-$OpMode-$((Get-Date).ToString('yyyyMMdd-HHmmss')).log")
            $state.OpLogFile = $opLog
            $state.OpLogOffset = 0
            & $setBusyState $true
            $txtFooterStat.Text = "در حال اجرای $OpMode ..."
            $txtFooterStat.Foreground = & $toBrush '#E5A94C'
            & $appendLog "=== شروع عملیات $OpMode برای $($pkg.PackageFullName) ==="

            $procStat = Get-ClaudeProcessStatus -InstallLocation $pkg.InstallLocation
            $needsAdmin = $false
            if ($OpMode -ne 'DryRun') {
                if ($pkg.RequiresAdmin) { $needsAdmin = $true }
                if ($OpMode -eq 'Apply' -and $cfg.syncCoworkService -and $procStat.CoworkServiceExists) { $needsAdmin = $true }
                if ($OpMode -eq 'Restore' -and $procStat.CoworkServiceExists) { $needsAdmin = $true }
            }

            if ($needsAdmin -and -not (Test-IsAdministrator)) {
                $argList = @(
                    '-NoProfile',
                    '-ExecutionPolicy', 'Bypass',
                    '-WindowStyle', 'Hidden',
                    '-File', "`"$MainScriptPath`"",
                    "-$OpMode",
                    '-InstallIndex', $state.SelectedIndex,
                    '-LogPath', "`"$opLog`"",
                    '-NoElevate'
                )
                if ($OpMode -eq 'Apply') {
                    $argList += '-Force'
                    if ($cfg.syncCoworkService) { $argList += '-SyncCoworkService' } else { $argList += '-SkipCoworkSync' }
                    if ($cfg.applyQuickEntry) { $argList += '-ApplyQuickEntry' }
                }
                try {
                    & $appendLog '[INFO] در حال درخواست دسترسی Administrator (UAC)...'
                    $proc = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList -PassThru
                    $state.ElevatedProc = $proc
                } catch {
                    & $appendLog "[WARN] عملیات UAC لغو یا با خطا مواجه شد: $($_.Exception.Message)"
                    $state.OpLogFile = ''
                    & $setBusyState $false
                }
                return
            }

            $rs = [runspacefactory]::CreateRunspace()
            $rs.ApartmentState = 'STA'
            $rs.Open()
            $psCmd = [powershell]::Create()
            $psCmd.Runspace = $rs

            $null = $psCmd.AddScript({
                param($MainScript, $Mode, $Idx, $LogPath, $SyncCw, $ApplyQw)
                $argsMap = @{
                    InstallIndex = $Idx
                    LogPath      = $LogPath
                    NoElevate    = $true
                }
                if ($Mode -eq 'Apply') {
                    $argsMap['Apply'] = $true
                    $argsMap['Force'] = $true
                    if ($SyncCw) { $argsMap['SyncCoworkService'] = $true } else { $argsMap['SkipCoworkSync'] = $true }
                    if ($ApplyQw) { $argsMap['ApplyQuickEntry'] = $true }
                } elseif ($Mode -eq 'Restore') {
                    $argsMap['Restore'] = $true
                } else {
                    $argsMap['DryRun'] = $true
                }
                & $MainScript @argsMap 2>&1 | ForEach-Object { $_.ToString() }
            }).AddArgument($MainScriptPath).AddArgument($OpMode).AddArgument($state.SelectedIndex).AddArgument($opLog).AddArgument([bool]$cfg.syncCoworkService).AddArgument([bool]$cfg.applyQuickEntry)

            $asyncRes = $psCmd.BeginInvoke()
            $state.ActiveTask = @{
                Runspace    = $rs
                PowerShell  = $psCmd
                AsyncResult = $asyncRes
            }
        }

        # Guarded event wiring
        $sldScale.Add_ValueChanged({ if (-not $state.SuppressUiEvents) { & $updatePreviewAndLabels } })
        $sldWeight.Add_ValueChanged({ if (-not $state.SuppressUiEvents) { & $updatePreviewAndLabels } })
        $sldLH.Add_ValueChanged({ if (-not $state.SuppressUiEvents) { & $updatePreviewAndLabels } })
        $sldCodeScale.Add_ValueChanged({ if (-not $state.SuppressUiEvents) { & $updatePreviewAndLabels } })
        $chkEnableRtl.Add_Checked({ if (-not $state.SuppressUiEvents) { & $updatePreviewAndLabels } })
        $chkEnableRtl.Add_Unchecked({ if (-not $state.SuppressUiEvents) { & $updatePreviewAndLabels } })
        $chkCodeLigatures.Add_Checked({ if (-not $state.SuppressUiEvents) { & $updatePreviewAndLabels } })
        $chkCodeLigatures.Add_Unchecked({ if (-not $state.SuppressUiEvents) { & $updatePreviewAndLabels } })

        $cmbInst.Add_SelectionChanged({
            if ($state.SuppressUiEvents -or $state.IsBusy) { return }
            if ($cmbInst.SelectedIndex -ge 0 -and $cmbInst.SelectedIndex -lt $state.Installs.Count) {
                if ($state.SelectedIndex -ne $cmbInst.SelectedIndex) {
                    $state.SelectedIndex = $cmbInst.SelectedIndex
                    & $updateSelectedInstallStatus
                }
            }
        })

        $pickFontDialog = {
            param([ValidateSet('prose', 'code')][string]$Kind)
            $dlg = New-Object System.Windows.Forms.OpenFileDialog
            $dlg.Title = if ($Kind -eq 'code') { 'انتخاب فایل فونت کد (woff2 / woff / ttf / otf)' } else { 'انتخاب فایل فونت فارسی (woff2 / woff / ttf / otf)' }
            $dlg.Filter = 'Font Files (*.woff2;*.woff;*.ttf;*.otf)|*.woff2;*.woff;*.ttf;*.otf'
            if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                $pickedName = [System.IO.Path]::GetFileNameWithoutExtension($dlg.FileName)
                $prevSup = $state.SuppressUiEvents
                $state.SuppressUiEvents = $true
                try {
                    if ($Kind -eq 'code') {
                        $state.CustomCodeFontPath = $dlg.FileName
                        $state.CustomCodeFontName = $pickedName
                        $state.CodeFontPreset = 'custom'
                        & $selectComboByTag $cmbCodeFontPreset 'custom'
                    } else {
                        $state.CustomFontPath = $dlg.FileName
                        $state.CustomFontName = $pickedName
                        $state.FontPreset = 'custom'
                        & $selectComboByTag $cmbFontPreset 'custom'
                    }
                    & $updateFontSummaryDisplay
                    & $updatePreviewAndLabels
                } finally {
                    $state.SuppressUiEvents = $prevSup
                }
                & $saveUiSettings | Out-Null
                $lbl = if ($Kind -eq 'code') { 'فونت کد دلخواه' } else { 'فونت فارسی دلخواه' }
                & $appendLog "[INFO] $lbl تنظیم شد: $($dlg.FileName)"
                return $true
            }
            return $false
        }

        $cmbFontPreset.Add_SelectionChanged({
            if ($state.SuppressUiEvents -or $state.IsBusy) { return }
            $item = $cmbFontPreset.SelectedItem
            if ($null -eq $item -or -not $item.Tag) { return }
            $tag = [string]$item.Tag
            if ($tag -eq $state.FontPreset) { return }

            if ($tag -eq 'iranyekan' -and -not $hasBuiltInIranYekan) {
                & $appendLog '[WARN] فونت ایران‌یکان تجاری است و در نسخه عمومی همراه مخزن نیست؛ لطفاً فایل فونت مجاز خود را انتخاب کنید یا در lib\payload\fonts\iranyekan\ قرار دهید.'
                $picked = if ($TestInitOnly) { $false } else { & $pickFontDialog 'prose' }
                if (-not $picked) {
                    $prevSup = $state.SuppressUiEvents
                    $state.SuppressUiEvents = $true
                    try { & $selectComboByTag $cmbFontPreset $state.FontPreset } finally { $state.SuppressUiEvents = $prevSup }
                }
                return
            }

            if ($tag -eq 'custom') {
                if ($state.CustomFontPath -and (Test-Path -LiteralPath $state.CustomFontPath)) {
                    $state.FontPreset = 'custom'
                    & $updateFontSummaryDisplay
                    & $updatePreviewAndLabels
                    & $saveUiSettings | Out-Null
                    & $appendLog "[INFO] فونت انتخابی فعال شد: $($state.CustomFontName)"
                } else {
                    $picked = & $pickFontDialog 'prose'
                    if (-not $picked) {
                        $prevSup = $state.SuppressUiEvents
                        $state.SuppressUiEvents = $true
                        try { & $selectComboByTag $cmbFontPreset $state.FontPreset } finally { $state.SuppressUiEvents = $prevSup }
                    }
                }
                return
            }

            $state.FontPreset = $tag
            & $updateFontSummaryDisplay
            & $updatePreviewAndLabels
            & $saveUiSettings | Out-Null
            & $appendLog "[INFO] فونت فارسی پیش‌فرض تغییر کرد به: $tag"
        })

        $cmbCodeFontPreset.Add_SelectionChanged({
            if ($state.SuppressUiEvents -or $state.IsBusy) { return }
            $item = $cmbCodeFontPreset.SelectedItem
            if ($null -eq $item -or -not $item.Tag) { return }
            $tag = [string]$item.Tag
            if ($tag -eq $state.CodeFontPreset) { return }

            if ($tag -eq 'iranyekan' -and -not $hasBuiltInIranYekan) {
                & $appendLog '[WARN] فونت ایران‌یکان تجاری است و در نسخه عمومی همراه مخزن نیست؛ لطفاً فایل فونت مجاز خود را انتخاب کنید یا در lib\payload\fonts\iranyekan\ قرار دهید.'
                $picked = if ($TestInitOnly) { $false } else { & $pickFontDialog 'prose' }
                if (-not $picked) {
                    $prevSup = $state.SuppressUiEvents
                    $state.SuppressUiEvents = $true
                    try { & $selectComboByTag $cmbFontPreset $state.FontPreset } finally { $state.SuppressUiEvents = $prevSup }
                }
                return
            }

            if ($tag -eq 'custom') {
                if ($state.CustomCodeFontPath -and (Test-Path -LiteralPath $state.CustomCodeFontPath)) {
                    $state.CodeFontPreset = 'custom'
                    & $updateFontSummaryDisplay
                    & $updatePreviewAndLabels
                    & $saveUiSettings | Out-Null
                    & $appendLog "[INFO] فونت کد انتخابی فعال شد: $($state.CustomCodeFontName)"
                } else {
                    $picked = & $pickFontDialog 'code'
                    if (-not $picked) {
                        $prevSup = $state.SuppressUiEvents
                        $state.SuppressUiEvents = $true
                        try { & $selectComboByTag $cmbCodeFontPreset $state.CodeFontPreset } finally { $state.SuppressUiEvents = $prevSup }
                    }
                }
                return
            }

            $state.CodeFontPreset = $tag
            & $updateFontSummaryDisplay
            & $updatePreviewAndLabels
            & $saveUiSettings | Out-Null
            & $appendLog "[INFO] فونت بلوک‌های کد تغییر کرد به: $tag"
        })

        $btnPickFont.Add_Click({ $null = & $pickFontDialog 'prose' })
        $btnPickCodeFont.Add_Click({ $null = & $pickFontDialog 'code' })

        $btnResetSet.Add_Click({
            $def = Get-DefaultRtlSettings
            Save-RtlSettings -ScriptRoot $ScriptRoot -Settings $def
            & $loadSettingsIntoUi
            & $appendLog '[INFO] تمام تنظیمات به حالت پیش‌فرض بازنشانی شدند.'
        })

        $btnCloseClaude.Add_Click({
            if ($state.Installs.Count -eq 0) { return }
            $pkg = $state.Installs[$state.SelectedIndex]
            try {
                Stop-ClaudeProcessesCleanly -InstallLocation $pkg.InstallLocation
                & $appendLog '[OK] کلاد دسکتاپ بسته شد.'
            } catch {
                & $appendLog "[ERROR] $($_.Exception.Message)"
            }
            & $refreshStatus
        })

        $btnLaunchClaude.Add_Click({
            if ($state.Installs.Count -eq 0) { return }
            $pkg = $state.Installs[$state.SelectedIndex]
            try {
                Start-ClaudeDesktopApp -PkgInfo $pkg
                & $appendLog '[OK] درخواست اجرای کلاد دسکتاپ ارسال شد.'
            } catch {
                & $appendLog "[ERROR] $($_.Exception.Message)"
            }
        })

        $btnRefresh.Add_Click({ & $refreshStatus })
        $btnApply.Add_Click({ & $startOperation 'Apply' })
        $btnRestore.Add_Click({ & $startOperation 'Restore' })
        $btnDryRun.Add_Click({ & $startOperation 'DryRun' })

        $window.Add_Closing({
            $pollTimer.Stop()
            if (-not $TestInitOnly) {
                & $saveUiSettings | Out-Null
            }
        })

        & $loadSettingsIntoUi
        if ($TestInitOnly -and ($TestFontPreset -or $TestCodeFontPreset)) {
            $prevSup = $state.SuppressUiEvents
            $state.SuppressUiEvents = $true
            try {
                if ($TestFontPreset) {
                    $effTestFont = $TestFontPreset
                    if ($effTestFont -eq 'iranyekan' -and -not $hasBuiltInIranYekan) {
                        $effTestFont = 'vazirmatn'
                        & $appendLog '[WARN] فایل‌های ایران‌یکان موجود نیستند؛ پیش‌فرض روی وزیرمتن (vazirmatn) تنظیم شد.'
                    }
                    $state.FontPreset = $effTestFont
                    & $selectComboByTag $cmbFontPreset $effTestFont
                }
                if ($TestCodeFontPreset) {
                    $state.CodeFontPreset = $TestCodeFontPreset
                    & $selectComboByTag $cmbCodeFontPreset $TestCodeFontPreset
                }
                & $updateFontSummaryDisplay
                & $updatePreviewAndLabels
            } finally {
                $state.SuppressUiEvents = $prevSup
            }
        }
        & $refreshStatus
        $state.SuppressUiEvents = $false
        & $appendLog '[INFO] آماده است. برای اعمال تغییرات تایپوگرافی روی «اعمال / به‌روزرسانی پچ» کلیک کنید.'

        if ($TestInitOnly) {
            $pollTimer.Stop()
            $snap = [PSCustomObject]@{
                Ok                    = $true
                Title                 = $window.Title
                UiFontFamily          = $uiFont
                FontPreset            = $state.FontPreset
                FontDisplay           = $txtFontDisp.Text
                CodeFontPreset        = $state.CodeFontPreset
                CodeFontDisplay       = $txtCodeFontDisp.Text
                CodeLigatures         = [bool]$chkCodeLigatures.IsChecked
                CodeFontScale         = [int][Math]::Round($sldCodeScale.Value)
                PreviewBadgeText      = $prevBadge.Text
                PreviewFontFamily     = [string]$prevFa.FontFamily.Source
                PreviewCodeFontFamily = [string]$prevCodeBlock.FontFamily.Source
                InstallCount          = @($state.Installs).Count
                SelectedIndex         = $cmbInst.SelectedIndex
                TxtInstallInfo       = $txtInstInfo.Text
                TxtPatchState        = $txtPatchState.Text
                TxtBackupState       = $txtBackup.Text
                TxtCoworkState       = $txtCowork.Text
                TxtRunningState      = $txtRunning.Text
                PreviewFaDirection   = [string]$prevFa.FlowDirection
                PreviewFaFontSize    = $prevFa.FontSize
                LogDrawerVisibility  = [string]$logDrawer.Visibility
                SuppressUiEventsFlag = $state.SuppressUiEvents
            }
            $window.Close()
            return $snap
        }

        $null = $window.ShowDialog()
    } catch {
        $errTime = (Get-Date).ToString('yyyyMMdd-HHmmss')
        $errFile = Join-Path $logsDir "claude-rtl-gui-error-$errTime.log"
        $errText = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] GUI Error: $($_.Exception.Message)`r`n$($_.ScriptStackTrace)`r`n$($_.Exception.ToString())"
        try {
            [System.IO.File]::WriteAllText($errFile, $errText, [System.Text.UTF8Encoding]::new($true))
        } catch {}
        if (-not $TestInitOnly -and [Environment]::UserInteractive) {
            try {
                [System.Windows.MessageBox]::Show(
                    "خطا در راه‌اندازی رابط کاربری:`n`n$($_.Exception.Message)`n`nفایل لاگ:`n$errFile",
                    'Claude RTL Manager - خطا',
                    [System.Windows.MessageBoxButton]::OK,
                    [System.Windows.MessageBoxImage]::Error
                ) | Out-Null
                $_.Exception.Data['GuiErrorReported'] = $true
            } catch {}
        }
        throw
    }
}
