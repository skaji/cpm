use v5.24;
use warnings;
use utf8;
use Test::More;
use JSON::PP ();
use CPAN::Meta;
use App::cpm::SBOM;
use App::cpm::Distribution;

my $installed = App::cpm::Distribution->new(distfile => 'A/AU/AUTHOR/Example-1.23.tar.gz', uri => 'https://example.org/authors/id/A/AU/AUTHOR/Example-1.23.tar.gz');
$installed->meta(CPAN::Meta->new({ name => 'Example', version => '1.23', license => 'perl', x_spdx_expression => 'MIT OR Apache-2.0' }));
$installed->installed(1);
$installed->requirements(runtime => App::cpm::Requirement->new('Prebuilt::One' => '1', 'Prebuilt::Two' => 0, 'Incompatible' => '3', 'Missing' => 0, 'perl' => 0));
my $prebuilt = App::cpm::Distribution->new(distfile => 'A/AU/AUTHOR/Prebuilt-2.tar.gz', uri => 'https://example.org/authors/id/A/AU/AUTHOR/Prebuilt-2.tar.gz');
$prebuilt->meta({ name => 'Prébuilt', version => '2', x_spdx_expression => 'Artistic-2.0' });
$prebuilt->installed(1);
$prebuilt->prebuilt(1);
$prebuilt->provides([{ package => 'Prebuilt::One', version => 2 }, { package => 'Prebuilt::Two', version => 2 }]);
$prebuilt->requirements(runtime => App::cpm::Requirement->new('Prebuilt::One' => 0));
my $other = App::cpm::Distribution->new(source => 'cpan', uri => 'https://example.org/example.tar.gz');
$other->provides([{ package => 'Incompatible', version => 2 }]);
$other->installed(1);
my $distributions = [$other, $prebuilt, $installed];

my $json = '';
open my $fh, '>', \$json or die $!;
binmode $fh, ':utf8' or die $!;
App::cpm::SBOM->new->generate($distributions, $fh);
close $fh or die $!;
my $bom = JSON::PP->new->utf8->decode($json);
is $bom->{bomFormat}, 'CycloneDX', 'CycloneDX format';
is $bom->{specVersion}, '1.6', 'specification version';
is_deeply $bom->{metadata}{tools}{components}, [
    { type => 'application', name => 'cpm', version => "$App::cpm::VERSION" },
], 'records cpm as the SBOM generator';
is_deeply $bom->{components}, [
    { type => 'library', 'bom-ref' => 'component-1', name => 'Example', version => '1.23',
      licenses => [{ expression => 'MIT OR Apache-2.0' }],
      externalReferences => [{ type => 'source-distribution', url => 'https://example.org/authors/id/A/AU/AUTHOR/Example-1.23.tar.gz' }] },
    { type => 'library', 'bom-ref' => 'component-2', name => 'Prébuilt', version => '2',
      licenses => [{ expression => 'Artistic-2.0' }],
      externalReferences => [{ type => 'source-distribution', url => 'https://example.org/authors/id/A/AU/AUTHOR/Prebuilt-2.tar.gz' }] },
    { type => 'library', 'bom-ref' => 'component-3', name => 'https://example.org/example.tar.gz',
      externalReferences => [{ type => 'source-distribution', url => 'https://example.org/example.tar.gz' }] },
], 'supplied distributions appear';
is_deeply $bom->{dependencies}, [{ ref => 'component-1', dependsOn => ['component-2'] }],
    'runtime module requirements resolve to installed distributions without duplicates or self-dependencies';

for my $uri ('file:///tmp/example', 'git://example.org/repo', 'ssh://example.org/repo') {
    my $dist = App::cpm::Distribution->new(uri => $uri);
    my $output = '';
    open my $out, '>', \$output or die $!;
    eval { App::cpm::SBOM->new->generate([$dist], $out) };
    like $@, qr/does not currently support non-HTTP\(S\) source URIs/, "rejects $uri";
    is $output, '', 'no partial SBOM is written';
}
for my $source (qw(local git http)) {
    my $dist = App::cpm::Distribution->new(source => $source, uri => 'https://example.org/example.tar.gz');
    my $output = '';
    open my $out, '>', \$output or die $!;
    eval { App::cpm::SBOM->new->generate([$dist], $out) };
    like $@, qr/does not currently support source type: \Q$source\E/, "rejects source type $source";
    is $output, '', 'no partial SBOM is written';
}
{
    my $dist = App::cpm::Distribution->new(distfile => 'example.tar.gz');
    my $output = '';
    open my $out, '>', \$output or die $!;
    eval { App::cpm::SBOM->new->generate([$dist], $out) };
    like $@, qr/SBOM generation requires a source URI for example\.tar\.gz/, 'rejects a missing URI';
    is $output, '', 'no partial SBOM is written';
}

for my $case (
    ['apache_1_1', 'Apache-1.1'], ['apache_2_0', 'Apache-2.0'],
    ['artistic_2', 'Artistic-2.0'], ['bsd', 'BSD-3-Clause'], ['freebsd', 'BSD-2-Clause'],
    ['mit', 'MIT'], ['mozilla_1_0', 'MPL-1.0'], ['mozilla_1_1', 'MPL-1.1'],
    ['openssl', 'OpenSSL'], ['perl_5', 'Artistic-1.0-Perl OR GPL-1.0-or-later'],
    ['qpl_1_0', 'QPL-1.0'], ['ssleay', 'SSLeay-standalone'], ['sun', 'SISSL'], ['zlib', 'Zlib'],
    ['gpl_2', undef], ['artistic_1', undef], ['unknown', undef], ['not_in_spec', undef],
    [undef, undef],
) {
    my ($input, $expected) = @$case;
    my $dist = App::cpm::Distribution->new(distfile => 'example.tar.gz', uri => 'https://example.org/example.tar.gz');
    $dist->meta({ name => 'Example', version => '1', license => defined $input ? [$input] : undef });
    my $output = '';
    open my $out, '>', \$output or die $!;
    App::cpm::SBOM->new->generate([$dist], $out);
    close $out or die $!;
    my $component = JSON::PP->new->decode($output)->{components}[0];
    is_deeply $component->{licenses}, defined $expected ? [{ expression => $expected }] : undef,
        'license mapping for ' . ($input // 'missing');
}
done_testing;
