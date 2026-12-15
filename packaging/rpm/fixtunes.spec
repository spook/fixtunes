%{!?perl_vendorlib: %global perl_vendorlib %{_datadir}/perl5/vendor_perl}

Name:       fixtunes
Version:    @VERSION@
Release:    1%{?dist}
Summary:    Tools to clean up a music library
License:    MIT
BuildArch:  noarch
Source0:    fixtunes-%{version}.tar.gz
BuildRequires: perl-interpreter
BuildRequires: perl-podlators
Requires:   perl-interpreter >= 5.36
Requires:   perl(MP3::Tag)
Requires:   perl(JSON::XS)
Requires:   perl(Const::Fast)
Requires:   perl(URI::Escape)
Recommends: ffmpeg

%description
fixtunes corrects the file names, folder layout and ID3 tags of a music
library.  tuneup builds a new, de-duplicated library from old ones, and
ft-hash hashes the audio of MP3 files while ignoring their tags.

%prep
%setup -q

%build
./build man

%install
DESTDIR=%{buildroot} PREFIX=%{_prefix} PERLLIB=%{perl_vendorlib} ./build install
rm -rf %{buildroot}%{_prefix}/share/doc/fixtunes

%files
%license LICENSE
%doc README.md
%{_bindir}/fixtunes
%{_bindir}/tuneup
%{_bindir}/ft-hash
%{perl_vendorlib}/FixTunes.pm
%{perl_vendorlib}/TuneUp.pm
%{_mandir}/man1/*.1*

%changelog
* Mon Dec 14 2026 Steve <spook@ushaunted.com> - @VERSION@-1
- Initial package
