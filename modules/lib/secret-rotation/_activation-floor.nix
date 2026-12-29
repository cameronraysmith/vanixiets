# The oldest commit `vanixiets-activate --rev` activates and `clan-update-ask`
# deploys (both packages under pkgs/by-name read it): the post-quantum-readers
# batch's re-encryption of every secret file, before which a commit's secrets
# do not decrypt with the hosts' present keys.
# A later key replacement that drops an earlier identity from the hosts raises
# it to that replacement's commit on main.
# `commit` is its id in the public repository, `commitInOrbifold` its id in the
# repository that holds this one in a folder, where every commit has another id.
# The leading underscore keeps import-tree from loading this data as a module.
{
  commit = "11fccc601e361adcfa0a1b71d8578d82b082604a";
  commitInOrbifold = "b3a8a6f8a04746bed6487e53e6ac838119717f2e";
  subject = "feat(secrets): re-encrypt every file to post-quantum readers";
}
