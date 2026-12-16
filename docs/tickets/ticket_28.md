
  # #28 Deploy Pleroma federation test environment with OTP release (closed)  
                                                                              
  @lumenpink created 2026-09-21 22:11                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated, lightweight Docker Compose test environment dedicated  
  solely to testing federation with Pleroma / Akkoma.                         
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/pleroma/docker-   
  compose.yml) running lightweight Pleroma OTP release and postgres.          
  2. Caddy reverse proxy mapping pleroma.local and indieinabox.local.         
  3. Automated provisioning script (pleroma_init.sh) creating admin/test user,
  testing follow, mentions, and emoji reactions.                              
  4. Independent execution.                                                   

