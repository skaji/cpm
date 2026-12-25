use v5.24;
use warnings;
use experimental qw(lexical_subs signatures);
use Test::More;
use lib "xt/lib";
use CLI;
use Path::Tiny;

my $cpanfile = Path::Tiny->tempfile;
$cpanfile->spew(<<'___');
requires 'CPAN::Mirror::Tiny', '< 0.05';
requires 'HTTP::Tinyish', '== 0.06';
requires 'App::ChangeShebang',
    git => 'https://github.com/skaji/change-shebang',
    ref => '0.05';
requires 'Try::Tiny',
    url => 'https://cpan.metacpan.org/authors/id/E/ET/ETHER/Try-Tiny-0.30.tar.gz';
___

with_same_local {
    my $r = cpm_install "--cpanfile", "$cpanfile";
    is $r->exit, 0 or diag $r->err;
    like $r->log, qr/CPAN-Mirror-Tiny-0\.04\| Successfully installed distribution/;
    like $r->log, qr/HTTP-Tinyish-0\.06\| Successfully installed distribution/;
    like $r->log, qr{\Qhttps://github.com/skaji/change-shebang| Successfully installed distribution};
    like $r->log, qr/Try-Tiny-0\.30\| Successfully installed distribution/;
    like $r->log, qr/Resolved CPAN::Mirror::Tiny.*from MetaDB/;
    like $r->log, qr/Resolved HTTP::Tinyish.*from MetaDB/;
    like $r->log, qr/Resolved App::ChangeShebang.*from Custom/;
    like $r->log, qr/Resolved Try::Tiny.*from Custom/;
    note $r->err;
    my $file = path($r->local, "lib/perl5/App/ChangeShebang.pm");
    my $content = $file->slurp_raw;
    my $want = q{our $VERSION = '0.05';};
    like $content, qr{\Q$want};

    # 2nd time; only install git
    $r = cpm_install "--cpanfile", "$cpanfile";
    is $r->exit, 0;
    like $r->log, qr{\Qhttps://github.com/skaji/change-shebang| Successfully installed distribution};
    unlike $r->err, qr/CPAN-Mirror-Tiny/;
    unlike $r->err, qr/HTTP-Tinyish/;
    unlike $r->err, qr/Try-Tiny/;
};

$cpanfile->spew(<<'___');
requires 'Path::Class', 0.26,
  dist => "KWILLIAMS/Path-Class-0.26.tar.gz";

# omit version specifier
requires 'Hash::MultiValue',
  dist => "MIYAGAWA/Hash-MultiValue-0.15.tar.gz";

# use dist + mirror
requires 'Cookie::Baker',
  dist => "KAZEBURO/Cookie-Baker-0.08.tar.gz",
  mirror => "http://www.cpan.org/";

# use the full URL
requires 'Try::Tiny', 0.28,
  url => "http://backpan.perl.org/authors/id/E/ET/ETHER/Try-Tiny-0.28.tar.gz";
___

with_same_local {
    my $r = cpm_install "--cpanfile", "$cpanfile";
    is $r->exit, 0;

    like $r->log, qr/Hash-MultiValue-0\.15\| Successfully installed distribution/;
    like $r->log, qr/Path-Class-0\.26\| Successfully installed distribution/;
    like $r->log, qr/Cookie-Baker-0\.08\| Successfully installed distribution/;
    like $r->log, qr!Fetching \Qhttp://www.cpan.org/authors/id/K/KA/KAZEBURO/Cookie-Baker-0.08.tar.gz\E!;
    like $r->log, qr/Try-Tiny-0\.28\| Successfully installed distribution/;
    like $r->log, qr!Fetching \Qhttp://backpan.perl.org/authors/id/E/ET/ETHER/Try-Tiny-0.28.tar.gz\E!;

    $r = cpm_install "--cpanfile", "$cpanfile";
    is $r->exit, 0;
    like $r->err, qr/All requirements are satisfied/;
};

$cpanfile->spew(<<'___');
requires 'Path::Class', 0.26,
  url => "KWILLIAMS/Path-Class-0.26.tar.gz";
___
my $r = cpm_install "--cpanfile", "$cpanfile";
isnt $r->exit, 0;
note $r->err;

$cpanfile->spew(<<'___');
requires 'Try::Tiny', 0.28,
  dist => "http://backpan.perl.org/authors/id/E/ET/ETHER/Try-Tiny-0.28.tar.gz";
___
$r = cpm_install "--cpanfile", "$cpanfile";
isnt $r->exit, 0;
note $r->err;

subtest relative_url => sub {
    require Archive::Tar;
    # relative file: urls are resolved after following symlinks (e.g. /var -> /private/var on macOS)
    my $tempdir = Path::Tiny->tempdir;
    my $dir = $tempdir->realpath;
    my $make_dist = sub {
        my ($name, $version) = @_;
        (my $package = $name) =~ s/-/::/g;
        (my $pm = "lib/$name.pm") =~ s{-}{/}g;
        my %file = (
            "Makefile.PL" => "use ExtUtils::MakeMaker;\nWriteMakefile(NAME => '$package', VERSION => '$version');\n",
            $pm => "package $package;\nour \$VERSION = '$version';\n1;\n",
            "META.json" => qq{{"name":"$name","version":"$version","abstract":"test","author":["cpm"],"license":["perl_5"],"dynamic_config":0,"release_status":"stable","generated_by":"hand","meta-spec":{"version":2},"prereqs":{}}\n},
        );
        my $root = $dir->child("patches", "$name-$version");
        for my $f (sort keys %file) {
            my $p = $root->child($f);
            $p->parent->mkpath;
            $p->spew($file{$f});
        }
        my $tar = Archive::Tar->new;
        $tar->add_data("$name-$version/$_", $file{$_}) for sort keys %file;
        $tar->write($dir->child("patches", "$name-$version.tar.gz")->stringify, Archive::Tar::COMPRESS_GZIP());
    };
    $make_dist->("CPM-RelURL-Rel", "1.0");
    $make_dist->("CPM-RelURL-Abs", "1.0");
    $make_dist->("CPM-RelURL-Dir", "1.0");

    # the cpanfile is not in the current directory,
    # so relative file: urls must resolve against the cpanfile's directory
    my $cpanfile = $dir->child("cpanfile");
    $cpanfile->spew(<<"___");
requires 'CPM::RelURL::Rel', url => 'file:patches/CPM-RelURL-Rel-1.0.tar.gz';
requires 'CPM::RelURL::Abs', url => 'file:$dir/patches/CPM-RelURL-Abs-1.0.tar.gz';
requires 'CPM::RelURL::Dir', url => 'file:patches/CPM-RelURL-Dir-1.0';
___
    my $r = cpm_install "--show-build-log-on-failure", "--cpanfile", "$cpanfile";
    is $r->exit, 0 or diag $r->err;
    like $r->log, qr{\Qfile://$dir/patches/CPM-RelURL-Rel-1.0.tar.gz| Successfully installed distribution\E};
    like $r->log, qr{\Qfile://$dir/patches/CPM-RelURL-Abs-1.0.tar.gz| Successfully installed distribution\E};
    like $r->log, qr{\Qfile://$dir/patches/CPM-RelURL-Dir-1.0| Successfully installed distribution\E};
    ok -f path($r->local, "lib/perl5/CPM/RelURL/$_.pm") for qw(Rel Abs Dir);

    # a plain path without a scheme is still unsupported
    $cpanfile->spew(<<'___');
requires 'CPM::RelURL::Rel', url => 'patches/CPM-RelURL-Rel-1.0.tar.gz';
___
    $r = cpm_install "--cpanfile", "$cpanfile";
    isnt $r->exit, 0;
    like $r->err, qr/Unsupported url/;

    # a symlinked cpanfile resolves relative file: urls against the directory of its target
    SKIP: {
        my $subdir = $dir->child("subdir");
        $subdir->mkpath;
        my $link = $subdir->child("cpanfile");
        skip "symlink is not available", 2 if !eval { symlink "../cpanfile", "$link" };
        $cpanfile->spew(<<'___');
requires 'CPM::RelURL::Rel', url => 'file:patches/CPM-RelURL-Rel-1.0.tar.gz';
___
        $r = cpm_install "--cpanfile", "$link";
        is $r->exit, 0 or diag $r->err;
        like $r->log, qr{\Qfile://$dir/patches/CPM-RelURL-Rel-1.0.tar.gz| Successfully installed distribution\E};
    }

    $cpanfile->spew(<<'___');
requires 'CPM::RelURL::Missing', url => 'file:patches/CPM-RelURL-Missing-1.0.tar.gz';
___
    $r = cpm_install "--cpanfile", "$cpanfile";
    isnt $r->exit, 0;
    like $r->err, qr/FAIL install CPM-RelURL-Missing-1\.0/;
    like $r->log, qr{Copying file://\Q$dir/patches/CPM-RelURL-Missing-1.0.tar.gz\E};
};

done_testing;
