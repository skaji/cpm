package App::cpm::Resolver::Custom;
use v5.24;
use warnings;
use experimental qw(lexical_subs signatures);

use App::cpm::DistNotation;
use Cwd ();
use File::Basename ();
use File::Spec;

sub new ($class, $ctx, %argv) {
    my $from = $argv{from};
    my $requirements = $argv{requirements};
    my $mirror = $argv{mirror} || 'https://cpan.metacpan.org/';
    $mirror =~ s{/*$}{/};

    my $self = bless {
        from => $from,
        path => $argv{path},
        mirror => $mirror,
        requirements => $requirements,
    }, $class;
    $self->_load;
    $self;
}

sub _load ($self) {
    my %resolve;
    for my $package (sort keys $self->{requirements}->%*) {
        my $req = $self->{requirements}{$package};

        my $uri;
        if ($uri = $req->{git}) {
            $resolve{$package} = {
                source => 'git',
                uri => $uri,
                ref => $req->{ref},
                provides => [{package => $package}],
            };
        } elsif ($uri = $req->{dist}) {
            my $dist = App::cpm::DistNotation->new_from_dist($uri);
            die "Unsupported dist '$uri' found in $self->{from}\n" if !$dist;
            my $cpan_uri = $dist->cpan_uri($req->{mirror} || $self->{mirror});
            $resolve{$package} = {
                source => 'cpan',
                uri => $cpan_uri,
                distfile => $dist->distfile,
                provides => [{package => $package}],
            };
        } elsif ($uri = $req->{url}) {
            $uri = $self->_relative_url($uri) if $uri =~ m{^file:(?!//).+};
            die "Unsupported url '$uri' found in $self->{from}\n" if $uri !~ m{^(?:https?|file)://};
            my $dist = App::cpm::DistNotation->new_from_uri($uri);
            my $source = $dist ? 'cpan' : $uri =~ m{^file://} ? 'local' : 'http';
            $resolve{$package} = {
                source => $source,
                uri => $dist ? $dist->cpan_uri : $uri,
                ($dist ? (distfile => $dist->distfile) : ()),
                provides => [{package => $package}],
            };
        }
    }
    $self->{resolve} = \%resolve;
}

# file:path/to/dist.tar.gz, relative to the directory of the dependency file
# (after resolving symlinks), or file:/abs/path/to/dist.tar.gz.
#
# "file:path/to/dist.tar.gz" is a URI whose hier-part is path-rootless
# (RFC 3986 section 3: path-rootless = segment-nz *( "/" segment )),
# i.e. a relative path, and URI::file reads it the same way:
#   URI->new("file:patches/Foo-1.0.tar.gz")->file   # patches/Foo-1.0.tar.gz
# whereas "file://patches/Foo-1.0.tar.gz" names the host "patches".
sub _relative_url ($self, $uri) {
    (my $path = $uri) =~ s{^file:}{};
    if (!File::Spec->file_name_is_absolute($path) && defined $self->{path}) {
        my $file = Cwd::abs_path($self->{path}) // $self->{path};
        $path = File::Spec->catfile(File::Basename::dirname($file), $path);
    }
    $path = File::Spec->rel2abs($path);
    $path =~ tr{\\}{/} if $^O eq 'MSWin32';
    "file://$path";
}

sub effective ($self) {
    $self->{resolve}->%* ? 1 : 0;
}

sub resolve ($self, $ctx, $task) {
    my $found = $self->{resolve}{$task->{package}};
    if (!$found) {
        return { error => "not found in $self->{from}" };
    }
    $found; # TODO handle version
}

1;
