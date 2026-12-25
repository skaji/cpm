package App::cpm::SBOM;
use v5.24;
use warnings;
use experimental qw(lexical_subs signatures);

use App::cpm::version;
use App::cpm;
use JSON::PP ();

my %LICENSE_EXPRESSION = (
    apache_1_1  => 'Apache-1.1',
    apache_2_0  => 'Apache-2.0',
    artistic_2  => 'Artistic-2.0',
    bsd         => 'BSD-3-Clause',
    freebsd     => 'BSD-2-Clause',
    mit         => 'MIT',
    mozilla_1_0 => 'MPL-1.0',
    mozilla_1_1 => 'MPL-1.1',
    openssl     => 'OpenSSL',
    perl_5      => 'Artistic-1.0-Perl OR GPL-1.0-or-later',
    qpl_1_0     => 'QPL-1.0',
    ssleay      => 'SSLeay-standalone',
    sun         => 'SISSL',
    zlib        => 'Zlib',
);

sub new ($class, @) { bless {}, $class }

sub generate ($self, $distributions, $fh) {
    my @components;
    my @distributions = sort { $a->distfile cmp $b->distfile } $distributions->@*;
    my %refs;
    for my $index (0 .. $distributions->$#*) {
        $refs{$distributions[$index]->distfile} = 'component-' . ($index + 1);
    }
    for my $dist (@distributions) {
        die "SBOM generation does not currently support source type: " . $dist->source . "\n"
            if $dist->source ne 'cpan';
        my $uri = $dist->uri;
        die "SBOM generation requires a source URI for " . ($dist->distfile // '(unknown distribution)') . "\n"
            if !defined $uri;
        die "SBOM generation does not currently support non-HTTP(S) source URIs: $uri\n"
            if $uri !~ m{\Ahttps?://};
        my $meta = $dist->meta;
        my $name = $meta && $meta->{name};
        my $version = $meta && $meta->{version};
        my $license = $meta && $meta->{x_spdx_expression};
        if (!defined $license || ref $license || !length $license) {
            my $meta_license = $meta && $meta->{license};
            $license = ref $meta_license eq 'ARRAY' && $meta_license->@* == 1
                && defined $meta_license->[0] && !ref $meta_license->[0]
                ? $LICENSE_EXPRESSION{$meta_license->[0]} : undef;
        }
        push @components, {
            type => "library",
            'bom-ref' => $refs{$dist->distfile},
            name => $name || $dist->distfile,
            (defined $version && length $version ? (version => "$version") : ()),
            (defined $license && !ref $license && length $license ? (licenses => [{ expression => $license }]) : ()),
            externalReferences => [{ type => "source-distribution", url => $uri }],
        };
    }
    my @dependencies;
    for my $dist (@distributions) {
        my %depends_on;
        for my $req ($dist->requirements('runtime')->as_array->@*) {
            next if $req->{package} eq 'perl';
            my @matches;
            for my $candidate (@distributions) {
                for my $provide ($candidate->provides->@*) {
                    next if $provide->{package} ne $req->{package};
                    next if $req->{version_range} && !App::cpm::version->parse($provide->{version} // 0)->satisfy($req->{version_range});
                    push @matches, $candidate;
                    last;
                }
            }
            $depends_on{$refs{$matches[0]->distfile}} = 1 if @matches == 1 && $matches[0]->distfile ne $dist->distfile;
        }
        push @dependencies, { ref => $refs{$dist->distfile}, dependsOn => [sort keys %depends_on] } if %depends_on;
    }
    my $bom = {
        bomFormat => "CycloneDX",
        specVersion => "1.6",
        version => 1,
        metadata => {
            tools => {
                components => [{ type => 'application', name => 'cpm', version => "$App::cpm::VERSION" }],
            },
        },
        components => \@components,
        (@dependencies ? (dependencies => \@dependencies) : ()),
        properties => [{ name => 'cpm:dependency-scope', value => 'Partial runtime dependencies among distributions installed in this run' }],
    };
    print {$fh} JSON::PP->new->canonical->pretty->encode($bom) or die "Cannot write SBOM: $!\n";
    return 1;
}

1;
